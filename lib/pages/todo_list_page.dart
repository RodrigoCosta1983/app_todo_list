// lib/pages/todo_list_page.dart

import 'dart:async';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:share_plus/share_plus.dart';
import 'package:todo_list/models/product_model.dart';
import 'package:todo_list/fiscal/fiscal_preview_page.dart';
import 'package:todo_list/services/shopping_list_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:convert';

/// A página principal da aplicação, que exibe e gere a lista de compras.
///
/// Esta página é um [StatefulWidget] para gerir o estado local da UI, como
/// o modo de pesquisa e os controladores de texto. A lógica de negócio
/// e a persistência de dados são delegadas ao [ShoppingListService].
class TodoListPage extends StatefulWidget {
  const TodoListPage({super.key});

  @override
  State<TodoListPage> createState() => _TodoListPageState();
}

class _TodoListPageState extends State<TodoListPage> with WidgetsBindingObserver {
  // --- STATE VARIABLES & CONTROLLERS ---

  /// Serviço responsável por toda a comunicação com o SharedPreferences.
  final _listService = ShoppingListService();

  /// Controlador para o campo de texto de adicionar novo produto.
  final _productNameController = TextEditingController();

  /// Controlador para o campo de texto de pesquisa.
  final _searchController = TextEditingController();

  /// Controlador para a [ListView] de produtos.
  final _scrollController = ScrollController();

  /// Mapa que armazena os controladores de texto para o campo "Valor" de cada produto.
  /// A chave é o ID do produto. Isto é crucial para preservar o texto durante rebuilds.
  final Map<String, TextEditingController> _valueControllers = {};

  /// A lista completa de produtos da lista atualmente carregada.
  List<Product> _products = [];

  /// A lista de produtos que é efetivamente exibida, após a aplicação do filtro de busca.
  List<Product> _filteredProducts = [];

  /// A lista com os nomes de todas as listas de compras salvas.
  List<String> _savedListNames = [];

  /// O nome da lista de compras atualmente carregada.
  String? _currentListName;

  /// Armazena o último produto removido para a funcionalidade "Desfazer".
  Product? _lastRemovedProduct;

  /// Armazena o índice do último produto removido.
  int? _lastRemovedProductIndex;

  /// Flag que controla se a barra de pesquisa está ativa.
  bool _isSearching = false;

  /// Armazena a versão da aplicação para ser exibida no dialog "Sobre".
  String _appVersion = '...';
  String _appBuildNumber = '...';


  /// Flag para rastrear se existem alterações não salvas na lista atual.
  bool _hasUnsavedChanges = false;

  // P04: revisão da lista e coordenação das operações de persistência.
  int _editRevision = 0;
  bool _initialDataReady = false;
  late final Future<void> _initialDataFuture;
  Future<void>? _autoSaveFuture;
  Future<void> _contextTail = Future<void>.value();
  int _contextOperations = 0;
  bool _deferredAutoSave = false;
  // P06: evita duas confirmações simultâneas para o mesmo caminho recebido.
  final Set<String> _pendingImportPaths = <String>{};

  bool get _canEdit => _initialDataReady && _contextOperations == 0;

  void _markChanged() {
    _editRevision++;
    _hasUnsavedChanges = true;
  }

  // --- LIFECYCLE METHODS ---

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Adiciona um listener para o controlador de busca para filtrar a lista em tempo real.
    _searchController.addListener(_filterProducts);
    // Carrega todos os dados iniciais necessários para a página.
    _initialDataFuture = _loadInitialData();

    // 1. Escuta se o app já estava aberto e recebeu o arquivo .lsc
    ReceiveSharingIntent.instance.getMediaStream().listen((List<SharedMediaFile> value) {
      if (value.isNotEmpty) _processarArquivoImportado(value.first.path);
    });

    // 2. Escuta se o app estava fechado e foi aberto pelo clique no arquivo .lsc
    ReceiveSharingIntent.instance.getInitialMedia().then((List<SharedMediaFile> value) {
      if (value.isNotEmpty) _processarArquivoImportado(value.first.path);
    });

  }

  @override
  void dispose() {
    // É crucial fazer o dispose de todos os controladores para evitar memory leaks.
    WidgetsBinding.instance.removeObserver(this);
    _productNameController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    for (var controller in _valueControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // --- LIFECYCLE METHODS ---

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Se o app for pausado, inativado ou fechado, executa o auto-save
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_performAutoSave());
    }
  }

  Future<void> _performAutoSave() {
    if (!_initialDataReady || _contextOperations != 0) {
      _deferredAutoSave = true;
      return Future<void>.value();
    }
    final running = _autoSaveFuture;
    if (running != null) return running;
    if (!_hasUnsavedChanges) return Future<void>.value();

    late final Future<void> task;
    task = _runAutoSave().whenComplete(() {
      if (identical(_autoSaveFuture, task)) _autoSaveFuture = null;
    });
    _autoSaveFuture = task;
    return task;
  }

  Future<void> _runAutoSave() async {
    // P03: uma lista nomeada esvaziada intencionalmente continua nomeada.
    // Uma lista vazia sem nome nao cria outra lista automaticamente.
    while (mounted && _hasUnsavedChanges) {
      final revision = _editRevision;
      final snapshot = List<Product>.of(_products);
      var listName = _currentListName;
      try {
        if (listName != null) {
          await _listService.saveNamedAndCurrent(listName, snapshot);
        } else if (snapshot.isEmpty) {
          await _listService.saveCurrentList(snapshot);
        } else {
          listName = await _listService.saveWithAutomaticName(
            'Lista_${DateFormat('dd-MM-yyyy_HHmm').format(DateTime.now())}', snapshot,
          );
        }
      } catch (_) {
        if (mounted) _showPersistenceError();
        return; // Sem repetição automática de uma gravação que falhou.
      }
      if (!mounted) return;
      setState(() {
        _currentListName = listName;
        // Uma edição feita durante a escrita continua pendente.
        if (_editRevision == revision) _hasUnsavedChanges = false;
      });
      await _refreshSavedListNames();
      // Se houve outra edição, a próxima volta grava o snapshot mais recente.
      // A fila do serviço impede que uma gravação anterior o sobrescreva.
    }
  }

  void _showPersistenceError() {
    if (!mounted) return;
    _showSnackBar(
      'Não foi possível concluir a gravação. Pode haver gravação parcial.',
      isError: true,
    );
  }

  Future<void> _refreshSavedListNames() async {
    try {
      await _loadSavedListNames();
    } catch (_) {
      if (mounted) {
        _showSnackBar('Não foi possível atualizar os nomes das listas.', isError: true);
      }
    }
  }

  // Trocas de contexto não começam enquanto houver autosave em curso.
  // A UI não admite edições durante a transição; importações recebidas
  // nesse intervalo entram na fila, sem iniciar uma gravação concorrente.
  Future<void> _runContextOperation(Future<void> Function() action) {
    if (!mounted) return Future<void>.value();
    setState(() {
      _contextOperations++;
    });
    FocusManager.instance.primaryFocus?.unfocus();

    final task = _contextTail.then((_) async {
      try {
        await _initialDataFuture;
        if (!mounted || !_initialDataReady) return;
        final running = _autoSaveFuture;
        if (running != null) await running;
        if (mounted) await action();
      } catch (_) {
        _showPersistenceError();
      }
    }).whenComplete(() {
      _contextOperations--;
      if (!mounted) return;
      setState(() {});
      if (_contextOperations == 0 && _deferredAutoSave) {
        _deferredAutoSave = false;
        unawaited(_performAutoSave());
      }
    });
    _contextTail = task;
    return task;
  }

  // --- CORE DATA LOGIC ---


  /// Verifica se há alterações não salvas antes de executar uma ação.
  Future<void> _confirmAndExecute(
    Future<void> Function() onExecute, {
    bool suppressDeferredOnPending = false,
  }) =>
      _runContextOperation(() async {
        try {
          if (await _confirmPendingChanges() && mounted) await onExecute();
        } finally {
          // P01: cancelar ou falhar na criação não deve salvar implicitamente
          // a lista anterior que continua pendente, por evento diferido.
          if (suppressDeferredOnPending && mounted && _hasUnsavedChanges) {
            _deferredAutoSave = false;
          }
        }
      });

  // P06: a importação já ocupa a fila de contexto quando chama este método.
  // Não enfileirar outra operação aqui: isso aguardaria a própria fila.
  Future<bool> _confirmPendingChanges() async {
    if (!mounted) return false;
    if (!_hasUnsavedChanges) return true;

    final String? action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Alterações não salvas"),
        content: Text(
          _currentListName != null
              ? "Deseja salvar as alterações na lista '$_currentListName' antes de sair?"
              : "Deseja salvar esta nova lista antes de sair?",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('cancel'),
            child: const Text("Cancelar"),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('discard'),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text("Sair sem salvar"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop('save'),
            child: const Text("Salvar"),
          ),
        ],
      ),
    );

    if (!mounted) return false;
    // O descarte só autoriza prosseguir; não limpa a pendência antecipadamente.
    if (action == 'discard') return true;
    if (action != 'save') return false;

    // Uma exceção sai pelo tratamento de _runContextOperation, antes da troca.
    var listName = _currentListName;
    if (listName == null) {
      listName = await _listService.saveWithAutomaticName(
        'Lista_${DateFormat('dd-MM-yyyy_HHmm').format(DateTime.now())}', _products,
      );
    } else {
      await _listService.saveNamedAndCurrent(listName, _products);
    }
    if (!mounted) return false;
    setState(() {
      _currentListName = listName;
      _hasUnsavedChanges = false;
    });
    await _refreshSavedListNames();
    return mounted;
  }

  /// Carrega todos os dados necessários ao iniciar a página.
  Future<void> _loadInitialData() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      _appVersion = packageInfo.version;
      _appBuildNumber = packageInfo.buildNumber;

      await _loadCurrentList();
      if (!mounted) return;
      await _loadSavedListNames();
      if (!mounted) return;
      setState(() => _initialDataReady = true);
      if (_contextOperations == 0 && _deferredAutoSave) {
        _deferredAutoSave = false;
        unawaited(_performAutoSave());
      }
    } catch (_) {
      if (mounted) {
        _showSnackBar('Não foi possível carregar as listas. Reabra o aplicativo.', isError: true);
      }
    }
  }

  /// Carrega a lista de produtos ativa a partir do serviço de persistência.
  Future<void> _loadCurrentList() async {
    final products = await _listService.loadCurrentList();
    if (!mounted) return;
    _products = products;
    _sortProducts(); // Ordena a lista
    _filterProducts(); // Aplica o filtro (inicialmente vazio)
  }

  /// Carrega os nomes de todas as listas salvas para exibir no Drawer.
  Future<void> _loadSavedListNames() async {
    final names = await _listService.getSavedListNames();
    if (mounted) {
      setState(() => _savedListNames = names);
    }
  }

  /// Salva a lista de produtos atual na persistência.
  Future<void> _saveCurrentList() async {
    if (!_canEdit) return;
    await _persistCurrentSnapshot();
  }

  Future<bool> _persistCurrentSnapshot() async {
    final revision = _editRevision;
    final snapshot = List<Product>.of(_products);
    try {
      await _listService.saveCurrentList(snapshot);
      return true;
    } catch (_) {
      if (mounted) {
        if (_editRevision == revision) {
          setState(() => _hasUnsavedChanges = true);
        }
        _showPersistenceError();
      }
      return false;
    }
  }

  /// Ordena a lista de produtos, colocando os mais recentes no topo.
  void _sortProducts() {
    if (_products.isNotEmpty) {
      _products.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
  }

  /// Adiciona um novo produto à lista.
  void _addProduct() {
    if (!_canEdit) return;
    final text = _productNameController.text.trim();
    if (text.isEmpty) return; // Não adiciona produtos sem nome

    final newProduct = Product(title: text);
    setState(() {
      _products.add(newProduct);
      _sortProducts(); // Reordena a lista com o novo produto no topo
      _markChanged();
    });

    _productNameController.clear();
    _filterProducts(); // Atualiza a lista filtrada
    _saveCurrentList(); // Salva o novo estado
    _showSnackBar('"${newProduct.title}" adicionado!');
  }

  /// Atualiza um produto existente na lista (ex: marcar como completo, alterar quantidade/valor).
  void _updateProduct(Product updatedProduct) {
    if (!_canEdit) return;
    final index = _products.indexWhere((p) => p.id == updatedProduct.id);
    if (index != -1) {
      setState(() {
        _products[index] = updatedProduct;
        _markChanged();
      });
      _filterProducts();
      _saveCurrentList();
    }
  }

  /// Remove um produto da lista e armazena-o temporariamente para a função "Desfazer".
  void _removeProduct(Product productToRemove) {
    if (!_canEdit) return;
    _lastRemovedProduct = productToRemove;
    _lastRemovedProductIndex =
        _products.indexWhere((p) => p.id == productToRemove.id);

    if (_lastRemovedProductIndex != -1) {
      setState(() {
        _products.removeAt(_lastRemovedProductIndex!);
        _markChanged();
      });
      _filterProducts();
      _saveCurrentList();
      _showSnackBar(
        '"${_lastRemovedProduct!.title}" removido.',
        onUndo: _undoRemove,
      );
    }
  }

  /// Reinsere o último produto removido na sua posição original.
  void _undoRemove() {
    if (!_canEdit) return;
    if (_lastRemovedProduct != null && _lastRemovedProductIndex != null) {
      setState(() {
        _products.insert(_lastRemovedProductIndex!, _lastRemovedProduct!);
        _markChanged();
      });
      _filterProducts();
      _saveCurrentList();
      // Limpa as variáveis de "undo" após o uso
      _lastRemovedProduct = null;
      _lastRemovedProductIndex = null;
    }
  }

  /// Limpa todos os produtos da lista atual.
  void _clearAllProducts() {
    if (!_canEdit) return;
    unawaited(_runContextOperation(() async {
      _clearCurrentContext();
      await _persistCurrentSnapshot();
    }));
  }

  void _clearCurrentContext() {
    setState(() {
      _products.clear();
      _currentListName = null; // A lista não tem mais um nome associado
      _markChanged();
    });
    _filterProducts();
  }

  // --- UI HELPER METHODS ---

  /// Filtra a lista de produtos com base no texto do campo de pesquisa.
  void _filterProducts() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredProducts = _products.where((product) {
        return product.title.toLowerCase().contains(query);
      }).toList();
    });
  }

  /// Calcula o valor total de todos os produtos na lista.
  double _calculateTotalValue() {
    return _products.fold(0.0, (sum, product) {
      return sum + (product.value * product.quantity);
    });
  }

  /// Abre uma URL externa no navegador padrão.
  Future<void> _launchURL(String url) async {
    try {
      final uri = Uri.parse(url);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw 'Não foi possível abrir a URL';
      }
    } catch (e) {
      _showSnackBar('Erro ao abrir a URL.', isError: true);
    }
  }

  /// Exibe uma [SnackBar] com uma mensagem e uma ação opcional de "Desfazer".
  void _showSnackBar(String message,
      {VoidCallback? onUndo, bool isError = false}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : null,
        action: onUndo != null
            ? SnackBarAction(label: 'Desfazer', onPressed: onUndo)
            : null,
      ),
    );
  }

  /// Solicita um nome. A persistência só começa após a confirmação do diálogo.
  Future<String?> _askListName(String title, String hint, String action) {
    String name = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          onChanged: (value) => name = value,
          decoration: InputDecoration(hintText: hint),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () {
              final trimmed = name.trim();
              if (trimmed.isNotEmpty) Navigator.of(dialogContext).pop(trimmed);
            },
            child: Text(action),
          ),
        ],
      ),
    );
  }

  // P05: só salvar a própria lista dispensa confirmação de substituição.
  // Criar e importar são novos conteúdos, mesmo se o nome for o atual.
  Future<ListNameCheck?> _askListDestination(
    String title, String hint, String action, {bool allowCurrent = false}
  ) async {
    while (mounted) {
      final name = await _askListName(title, hint, action);
      if (!mounted || name == null) return null;
      final destination = await _listService.inspectListName(name);
      if (!mounted) return null;
      if (!destination.exists || (allowCurrent && name == _currentListName)) {
        return destination;
      }
      final decision = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Nome de lista já utilizado'),
          content: Text('Já existe uma lista ou registro com o nome "$name". Substituir pode apagar seu conteúdo anterior.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('cancel'),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('rename'),
              child: const Text('Escolher outro nome'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('replace'),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Substituir'),
            ),
          ],
        ),
      );
      if (!mounted) return null;
      if (decision == 'replace') return destination;
      if (decision != 'rename') return null;
    }
    return null;
  }

  /// Exibe um diálogo para salvar a lista atual.
  Future<void> _showSaveDialog() => _runContextOperation(() async {
    final destination = await _askListDestination(
      'Salvar Lista Atual', 'Nome da lista', 'Salvar', allowCurrent: true,
    );
    if (!mounted || destination == null) return;
    final listName = destination.name;
    await _listService.saveNamedAndCurrent(listName, _products, destination: destination);
    if (!mounted) return;
    setState(() {
      _currentListName = listName;
      _hasUnsavedChanges = false;
    });
    await _refreshSavedListNames();
    if (mounted) _showSnackBar('Lista "$listName" salva com sucesso!');
  });

  /// Executada dentro de _confirmAndExecute.
  Future<void> _showCreateEmptyListDialog() async {
    final destination = await _askListDestination('Criar Nova Lista', 'Nome da nova lista', 'Criar');
    if (!mounted || destination == null) return;
    final newName = destination.name;
    // P01: o mesmo snapshot vazio é gravado na lista nomeada e na ativa,
    // na fila do serviço, antes de confirmar a troca de contexto.
    final newProducts = <Product>[];
    await _listService.saveNamedAndCurrent(newName, newProducts, destination: destination);
    if (!mounted) return;
    setState(() {
      _products = newProducts;
      _currentListName = newName;
      _editRevision++;
      _hasUnsavedChanges = false;
    });
    _filterProducts();
    await _refreshSavedListNames();
  }

  // --- WIDGET BUILD METHODS ---

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AbsorbPointer(
        absorbing: !_canEdit,
        child: Scaffold(
          onDrawerChanged: (isOpened) {
            if (isOpened) unawaited(_refreshSavedListNames());
          },
          appBar: _buildAppBar(),
          drawer: _buildDrawer(),
          body: Container(
            decoration: const BoxDecoration(
              image: DecorationImage(
                image: AssetImage("assets/images/fundo.webp"),
                fit: BoxFit.cover,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildInputArea(),
                  const SizedBox(height: 16),
                  Expanded(child: _buildProductList()),
                ],
              ),
            ),
          ),
          bottomNavigationBar: _buildTotalsAndActions(),
        ),
      ),
    );
  }

  /// Constrói a [AppBar] da página, que muda de acordo com o estado de busca.
  AppBar _buildAppBar() {
    return AppBar(
      title: _isSearching
          ? TextField(
        controller: _searchController,
        decoration: const InputDecoration(
          hintText: 'Pesquisar produtos...',
          border: InputBorder.none,
          hintStyle: TextStyle(color: Colors.black54),
        ),
        style: const TextStyle(color: Colors.black87, fontSize: 18),
        autofocus: true,
      )
          : Text(
        _currentListName ?? "Lista de Compras",
      ),
      actions: [
        IconButton(
          icon: Icon(_isSearching ? Icons.close : Icons.search),
          onPressed: () {
            setState(() {
              _isSearching = !_isSearching;
              if (!_isSearching) _searchController.clear();
            });
          },
        ),
        IconButton(
          icon: const Icon(Icons.save),
          onPressed: _showSaveDialog,
        ),
      ],
    );
  }

  /// Constrói o menu lateral [Drawer].
  Drawer _buildDrawer() {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const DrawerHeader(
            decoration: BoxDecoration(color: Colors.blue),
            child: Text("Menu",
                style: TextStyle(color: Colors.white, fontSize: 24)),
          ),
          ListTile(
            key: const ValueKey('fiscal_entry'),
            leading: const Icon(Icons.receipt_long),
            title: const Text('Leitura fiscal'),
            onTap: () {
              Navigator.of(context).pop();
              // Prévia independente: não troca a lista ativa nem descarta edições.
              // A fila existente mantém recepções .lsc ordenadas enquanto a rota está aberta.
              unawaited(_runContextOperation(() async {
                if (!mounted) return;
                await Navigator.of(context).push<void>(MaterialPageRoute<void>(
                  builder: (_) => const FiscalPreviewPage(),
                ));
              }));
            },
          ),
          ExpansionTile(
            title: const Text("Minhas Listas"),
            initiallyExpanded: true,
            children: [
              ListTile(
                leading: Icon(Icons.add_circle_outline,
                    color: Theme.of(context).primaryColor),
                title: const Text("Criar nova lista",
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () {
                  // Fecha o Drawer primeiro para depois mostrar o diálogo de criação
                  Navigator.of(context).pop();
                  _confirmAndExecute(
                    _showCreateEmptyListDialog,
                    suppressDeferredOnPending: true,
                  );
                },
              ),
              ..._savedListNames
                  .map((listName) => _buildSavedListItem(listName)),
            ],
          ),

          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text("Ajuda e Contato"),
            onTap: () {
              showDialog(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text("Sobre o aplicativo"),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                     const Text(
                         "Simplifique suas idas ao mercado!"
                     ),  const SizedBox(height: 5),
                      const Text(
                        "Este é um app de lista de compras desenvolvido por RodrigoCosta-DEV."
                      ), const SizedBox(height: 5),
                      const Text(
                          "Você pode criar, salvar, apagar e exportar listas como PDF e CSV."),
                      const SizedBox(height: 20),
                      InkWell(
                        onTap: () => _launchURL('https://rodrigocosta1983.github.io/rodrigocosta-dev.com/'),
                        child: Text(
                          'RodrigoCosta-DEV',
                          style: TextStyle(
                              color: Theme.of(context).primaryColor,
                              decoration: TextDecoration.underline),
                        ),

                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () => _launchURL('https://www.storeconnect.com.br/'),
                        child: Text(
                          'Store&Connect',
                          style: TextStyle(
                              color: Theme.of(context).primaryColor,
                              decoration: TextDecoration.underline),
                        ),

                      ),
                      const SizedBox(height: 8),// <<< Espaçamento entre o site e o e-mail
                      InkWell(
                        // O 'mailto:' avisa ao celular para abrir o app de e-mail
                        onTap: () => _launchURL('mailto:contato.rodrigocosta.dev@gmail.com'),
                        child: Text(
                          'contato.rodrigocosta.dev@gmail.com',
                          style: TextStyle(
                              fontSize: 14,
                              color: Theme.of(context).primaryColor, // Mudei para a cor do tema para mostrar que é clicável
                              decoration: TextDecoration.underline), // Sublinhado para manter o padrão de link
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Versão: $_appVersion+$_appBuildNumber',
                        style:
                        const TextStyle(fontSize: 14, color: Colors.grey ),
                      ),

                    ],
                  ),
                  actions: [
                    TextButton(
                      child: const Text("Fechar"),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Constrói um item da lista de compras salvas no [Drawer].
  Widget _buildSavedListItem(String listName) {
    return Dismissible(
      key: Key(listName),
      direction: DismissDirection.endToStart,
      background: Container(
          color: Colors.red,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: const Icon(Icons.delete, color: Colors.white)),
      confirmDismiss: (direction) async {
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text("Confirmar exclusão"),
              content: Text("Deseja apagar a lista \"$listName\"?"),
              actions: [
                TextButton(
                    onPressed: () =>
                        Navigator.of(dialogContext).pop(false),
                    child: const Text("Cancelar")),
                TextButton(
                    onPressed: () =>
                        Navigator.of(dialogContext).pop(true),
                    child: const Text("Apagar")),
              ],
            )) ??
            false;
        if (!confirmed || !mounted) return false;
        await _runContextOperation(() async {
          try {
            await _listService.deleteList(listName);
            if (!mounted) return;
            if (_currentListName == listName) {
              _clearCurrentContext();
              final activeSaved = await _persistCurrentSnapshot();
              if (!activeSaved) {
                await _refreshSavedListNames();
                return;
              }
            }
            await _refreshSavedListNames();
            if (mounted) _showSnackBar('Lista "$listName" apagada');
          } catch (_) {
            await _refreshSavedListNames();
            rethrow;
          }
        });
        // A lista é retirada do Drawer pela leitura do índice persistido,
        // não por uma animação de Dismissible antes da confirmação da escrita.
        return false;
      },
      child: ListTile(
        title: Text(listName,
            style: TextStyle(
                fontWeight: _currentListName == listName
                    ? FontWeight.bold
                    : FontWeight.normal)),
        onTap: () {
          _confirmAndExecute(() async {
            final products = await _listService.loadListByName(listName);
            if (!mounted) return;
            setState(() {
              _products = products;
              _editRevision++;
              _currentListName = listName;
              _hasUnsavedChanges = false; // A lista foi carregada, está "limpa"
            });
            _sortProducts();
            _filterProducts();
            Navigator.of(context).pop(); // Fecha o Drawer
          });
        },
      ),
    );
  }

  /// Constrói a área de input para adicionar novos produtos.
  Widget _buildInputArea() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _productNameController,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Adicione um produto',
              hintText: 'Ex: Arroz',
            ),
            onSubmitted: (_) => _addProduct(),
          ),
        ),
        const SizedBox(width: 8),
        ElevatedButton(
          onPressed: _addProduct,
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.all(12),
            shape: const CircleBorder(),
          ),
          child: const Icon(Icons.add, size: 30),
        ),
      ],
    );
  }

  /// Constrói a [ListView] que exibe os produtos.
  Widget _buildProductList() {
    if (_filteredProducts.isEmpty &&
        _products.isNotEmpty &&
        _searchController.text.isNotEmpty) {
      return const Center(
          child: Text("Nenhum produto encontrado.",
              style: TextStyle(fontSize: 18)));
    }

    if (_products.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.shopping_cart_checkout_rounded,
                size: 80, color: Colors.grey),
            SizedBox(height: 16),
            Text("Sua lista está vazia!",
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 20,
                    color: Colors.grey,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      );
    }

    // Usamos um ListView.builder para performance, construindo apenas os itens visíveis.
    return ListView.builder(
      controller: _scrollController,
      itemCount: _filteredProducts.length,
      itemBuilder: (context, index) {
        final product = _filteredProducts[index];
        // Garante que um controlador de valor exista para este produto.
        _valueControllers.putIfAbsent(
            product.id,
                () => TextEditingController(
                text: product.value > 0
                    ? product.value.toStringAsFixed(2)
                    : ''));
        return _buildProductItem(product);
      },
    );
  }

  /// Constrói o widget para um único item da lista de produtos.
  Widget _buildProductItem(Product product) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Dismissible(
        key: ValueKey(product.id),
        direction: DismissDirection.endToStart,
        background: Container(
            color: Colors.red,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: const Icon(Icons.delete, color: Colors.white)),
        onDismissed: (_) => _removeProduct(product),
        child: Column(
          children: [
            Row(
              children: [
                Checkbox(
                  value: product.completed,
                  onChanged: (value) =>
                      _updateProduct(product.copyWith(completed: value)),
                ),
                Expanded(
                  child: Text(
                    product.title,
                    style: TextStyle(
                      fontSize: 16,
                      decoration: product.completed
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                const SizedBox(width: 48), // Alinha com o Checkbox
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _valueControllers[product.id],
                    decoration: const InputDecoration(
                      labelText: "Valor",
                      border: OutlineInputBorder(),
                      prefixText: 'R\$ ',
                      isDense: true,
                      contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    ),
                    keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    onChanged: (text) {
                      final value = double.tryParse(text.replaceAll(',', '.')) ?? 0.0;
                      // Reutilize o método que já chama setState e salva os dados
                      _updateProduct(product.copyWith(value: value));
                    },
                    onSubmitted: (_) => _saveCurrentList(),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 4,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      const Text("Qtd:", style: TextStyle(fontSize: 16)),
                      IconButton(
                        icon: const Icon(Icons.remove_circle),
                        onPressed: product.quantity > 1
                            ? () => _updateProduct(
                            product.copyWith(quantity: product.quantity - 1))
                            : null,
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.red,
                          disabledForegroundColor:
                          Colors.grey.withOpacity(0.5),
                        ),
                      ),
                      Text(product.quantity.toString(),
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add_circle),
                        onPressed: () => _updateProduct(
                            product.copyWith(quantity: product.quantity + 1)),
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }


  /// Constrói o rodapé com o valor total e os botões de ação.
  Widget _buildTotalsAndActions() {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        mainAxisSize: MainAxisSize.min, // Encolhe para o tamanho do conteúdo
        children: [
          Text(
            'Valor total dos produtos: R\$ ${_calculateTotalValue().toStringAsFixed(2)}',
            style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black87),
          ),
          const SizedBox(height: 16),

          // --- BOTÕES ATUALIZADOS COM O ESTILO CORRETO ---

          // Botão "Limpar tudo" agora usa o tema
          ElevatedButton(
            onPressed: _products.isEmpty ? null : _clearAllProducts,
            child: const Text("Limpar tudo"),
          ),
          const SizedBox(height: 8),

          // Botões de Exportação agora usam o tema
          // Botões de Exportação agora usam o tema
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ElevatedButton.icon(
                icon: const Icon(Icons.share),
                label: const Text("CSV"),
                onPressed: _products.isEmpty ? null : _exportToCSV,
              ),
              const SizedBox(width: 8), // Diminuí o espaço para 8 para caberem os 3
              ElevatedButton.icon(
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text("PDF"),
                onPressed: _products.isEmpty ? null : _exportToPDF,
              ),
              const SizedBox(width: 8),
              // NOVO BOTÃO DE EXPORTAR .LSC
              ElevatedButton.icon(
                icon: const Icon(Icons.send_to_mobile),
                label: const Text("Enviar"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade50, // Destaca um pouco o botão principal
                ),
                onPressed: _products.isEmpty ? null : _exportToAppBackup,
              ),
            ],
          )
        ],
      ),
    );
  }

  // --- EXPORT METHODS ---
  //*******************************//
  // --- IMPORT / EXPORT (.LSC) ---

  /// Gera um arquivo com extensão personalizada (.lsc) para compartilhamento.
  Future<void> _exportToAppBackup() async {
    try {
      final String encodedData = json.encode(_products.map((p) => p.toJson()).toList());
      final String formattedDate = DateFormat('dd-MM-yyyy_HHmm').format(DateTime.now());
      final directory = await getTemporaryDirectory();

      // O arquivo agora usa a sua extensão .lsc
      final path = '${directory.path}/lista_$formattedDate.lsc';

      final file = File(path);
      await file.writeAsString(encodedData);

      // Abre a janela de compartilhamento do celular
      await Share.shareXFiles([XFile(path)], text: 'Aqui está a lista de compras!');
    } catch (e) {
      _showSnackBar('Erro ao gerar arquivo da lista.', isError: true);
      print("Erro Exportar .lsc: $e");
    }
  }

  /// Recebe o arquivo, valida seu conteúdo e protege a lista anterior.
  Future<void> _processarArquivoImportado(String filePath) async {
    if (!mounted) return;
    // Mantém o filtro de extensão do fluxo original.
    if (!filePath.toLowerCase().endsWith('.lsc')) {
      ReceiveSharingIntent.instance.reset();
      return;
    }
    // Um mesmo caminho em espera ou em confirmação não cria outro diálogo.
    // Depois de concluído/cancelado, uma nova recepção continua permitida.
    if (!_pendingImportPaths.add(filePath)) return;
    try {
      // Enfileirar antes da leitura preserva a ordem de chegada. O executor
      // aguarda a carga inicial e o autosave em curso e bloqueia edições.
      await _runContextOperation(() async {
        try {
          late final List<Product> importedProducts;
          try {
            final jsonString = await File(filePath).readAsString();
            if (!mounted) return;
            final List<dynamic> decodedData = json.decode(jsonString);
            importedProducts = decodedData.map((item) => Product.fromJson(item)).toList();
            ReceiveSharingIntent.instance.reset();
          } catch (_) {
            if (mounted) {
              _showSnackBar('Erro ao ler a lista. Arquivo pode estar corrompido.', isError: true);
            }
            return;
          }
          if (!mounted) return;
          final proceed = await _confirmPendingChanges();
          if (!mounted || !proceed) return;
          // P05 ainda decide colisões de nome. Nenhuma escrita de importação
          // ocorre antes das duas confirmações necessárias.
          await _showNameForImportedListDialog(importedProducts);
        } finally {
          // Cancelar, falhar ou fechar um diálogo não deve disparar um
          // salvamento diferido da lista que continua pendente. O próximo
          // evento normal de autosave pode solicitar uma nova gravação.
          if (mounted && _hasUnsavedChanges) _deferredAutoSave = false;
        }
      });
    } finally {
      _pendingImportPaths.remove(filePath);
    }
  }

  /// Diálogo auxiliar para salvar a lista recém-importada.
  Future<void> _showNameForImportedListDialog(List<Product> importedProducts) async {
    final destination = await _askListDestination(
      'Lista Recebida com Sucesso!', 'Dê um nome para salvar a lista', 'Salvar',
    );
    if (!mounted || destination == null) return;
    final newName = destination.name;
    // P02: grava o mesmo snapshot na lista nomeada e na lista ativa,
    // depois das confirmações P06/P05 e antes de trocar o contexto da tela.
    await _listService.saveNamedAndCurrent(newName, importedProducts, destination: destination);
    if (!mounted) return;
    setState(() {
      _products = importedProducts;
      _currentListName = newName;
      _editRevision++;
      _hasUnsavedChanges = false;
    });

    _sortProducts();
    _filterProducts();
    await _refreshSavedListNames();
    if (mounted) _showSnackBar('Lista salva como "$newName"!');
  }

  /// Gera um ficheiro CSV da lista atual e abre o menu de partilha.
  Future<void> _exportToCSV() async {
    try {
      List<List<String>> rows = [];
      rows.add(['Produto', 'Quantidade', 'Valor (R\$)']);
      for (var product in _products) {
        rows.add([
          product.title,
          product.quantity.toString(),
          product.value.toStringAsFixed(2),
        ]);
      }
      rows.add([]);
      rows.add(['Total', '', _calculateTotalValue().toStringAsFixed(2)]);

      String csv = const ListToCsvConverter().convert(rows, fieldDelimiter: ';');
      final String formattedDate =
      DateFormat('dd-MM-yyyy').format(DateTime.now());
      final directory = await getTemporaryDirectory();
      final path = '${directory.path}/lista_compras_$formattedDate.csv';
      final file = File(path);
      await file.writeAsString(csv);
      await Share.shareXFiles([XFile(path)],
          text: 'Minha lista de compras em CSV');
    } catch (e) {
      _showSnackBar('Erro ao exportar CSV.', isError: true);
    }
  }

  /// Gera um ficheiro PDF da lista atual e abre o menu de partilha.
  /// Gera um ficheiro PDF da lista atual e abre o menu de partilha.
  Future<void> _exportToPDF() async {
    try {
      final pdf = pw.Document();
      final now = DateTime.now();

      // MUDANÇA 1: Troquei o travessão por um hífen normal (-) para consertar o quadradinho na data
      final formattedDate = DateFormat('dd/MM/yyyy - HH:mm').format(now);

      pdf.addPage(
        // MUDANÇA 2: Usar MultiPage em vez de Page para permitir que a lista cresça
        pw.MultiPage(
          margin: const pw.EdgeInsets.all(24),
          // MUDANÇA 3: MultiPage retorna uma LISTA de widgets ( [ ] ) em vez de uma Column
          build: (pw.Context context) {
            return [
              pw.Center(
                child: pw.Text(
                  "Lista de Compras ${_currentListName != null ? '($_currentListName)' : ''}",
                  style: pw.TextStyle(
                      fontSize: 26, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Center(
                  child: pw.Text("Exportado em: $formattedDate",
                      style: const pw.TextStyle(
                          fontSize: 12, color: PdfColors.grey600))),
              pw.SizedBox(height: 20),
              pw.TableHelper.fromTextArray(
                headers: ['Produto', 'Quantidade', 'Valor (R\$)'],
                data: _products.map((product) {
                  return [
                    product.title,
                    product.quantity.toString(),
                    product.value.toStringAsFixed(2)
                  ];
                }).toList(),
                headerStyle: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold, fontSize: 14),
                cellStyle: const pw.TextStyle(fontSize: 12),
                headerDecoration:
                const pw.BoxDecoration(color: PdfColors.grey300),
                cellAlignment: pw.Alignment.centerLeft,
              ),
              pw.SizedBox(height: 20),
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(
                  'Total: R\$ ${_calculateTotalValue().toStringAsFixed(2)}',
                  style: pw.TextStyle(
                      fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
              ),
            ];
          },
        ),
      );

      final directory = await getTemporaryDirectory();
      final path = '${directory.path}/lista_compras.pdf';
      final file = File(path);
      await file.writeAsBytes(await pdf.save());
      await Share.shareXFiles([XFile(path)],
          text: 'Minha lista de compras em PDF');
    } catch (e) {
      _showSnackBar('Erro ao exportar PDF.', isError: true);
      print("LOG DE ERRO PDF: $e"); // Adicionado para facilitar descobrirmos futuros erros
    }
  }
}