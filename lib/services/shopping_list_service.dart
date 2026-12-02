// lib/shopping_list_service.dart

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/product_model.dart';

// P05: observação do destino, sem expor conteúdo à interface.
class ListNameCheck {
  final String name;
  final bool exists;
  final String _stamp;

  const ListNameCheck._(this.name, this.exists, this._stamp);
}

class ShoppingListService {
  // Constantes para evitar "magic strings" e erros de digitação.
  static const _currentProductsKey = 'current_products';
  static const _savedListsKey = 'saved_lists_keys';
  static String _listPrefix(String name) => 'list_$name';

  // F1-B.2 P04: fila única para o armazenamento legado, inclusive entre
  // instâncias do serviço. Uma falha é entregue ao chamador, sem travar a fila.
  static Future<void> _storageTail = Future<void>.value();
  static bool _reloadAfterFailure = false;

  Future<T> _ordered<T>(
    Future<T> Function(SharedPreferences prefs) action,
  ) {
    final result = _storageTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_reloadAfterFailure) {
          await prefs.reload();
          _reloadAfterFailure = false;
        }
        return await action(prefs);
      } catch (_) {
        // SharedPreferences pode atualizar seu cache antes do retorno da escrita.
        // A próxima operação precisa consultar novamente o armazenamento.
        _reloadAfterFailure = true;
        rethrow;
      }
    });
    _storageTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _requireWrite(Future<bool> result) async {
    if (!await result) {
      throw StateError('Falha na persistência da lista de compras.');
    }
  }

  String _encodeProducts(List<Product> products) =>
      json.encode(products.map((p) => p.toJson()).toList());

  List<Product> _decodeProducts(String? data) {
    if (data == null) return [];
    final List<dynamic> decodedData = json.decode(data);
    return decodedData.map((item) => Product.fromJson(item)).toList();
  }

  List<String> _readNames(SharedPreferences prefs) =>
      List<String>.of(prefs.getStringList(_savedListsKey) ?? const <String>[]);

  ListNameCheck _inspectName(SharedPreferences prefs, String name) {
    final key = _listPrefix(name);
    final hasKey = prefs.containsKey(key);
    final indexed = _readNames(prefs).contains(name);
    // Uma chave órfã ou um nome apenas no índice também está ocupado.
    final stamp = json.encode([hasKey, indexed, if (hasKey) prefs.get(key)]);
    return ListNameCheck._(name, hasKey || indexed, stamp);
  }

  Future<ListNameCheck> inspectListName(String name) =>
      _ordered((prefs) async => _inspectName(prefs, name));

  void _checkDestination(SharedPreferences prefs, String name, ListNameCheck? destination) {
    if (destination == null) return; // Compatibilidade do contrato legado.
    if (destination.name != name ||
        _inspectName(prefs, name)._stamp != destination._stamp) {
      throw StateError('O destino da lista mudou. Confirme novamente.');
    }
  }

  // Escolha e gravação na mesma posição da fila, sem sobrescrever nomes.
  Future<String> saveWithAutomaticName(String base, List<Product> products) {
    final encodedData = _encodeProducts(products);
    return _ordered((prefs) async {
      var name = base;
      var suffix = 2;
      while (_inspectName(prefs, name).exists) {
        name = '${base}_${suffix++}';
      }
      await _writeNamed(prefs, name, encodedData);
      await _requireWrite(prefs.setString(_currentProductsKey, encodedData));
      return name;
    });
  }

  Future<void> _writeNamed(
    SharedPreferences prefs, String listName, String encodedData,
  ) async {
    await _requireWrite(prefs.setString(_listPrefix(listName), encodedData));
    final savedLists = _readNames(prefs);
    if (!savedLists.contains(listName)) {
      savedLists.add(listName);
      await _requireWrite(prefs.setStringList(_savedListsKey, savedLists));
    }
  }

  // Carrega a lista que estava ativa na última sessão.
  Future<List<Product>> loadCurrentList() =>
      _ordered((prefs) async => _decodeProducts(prefs.getString(_currentProductsKey)));

  // Captura os bytes antes de aguardar a fila: mutações posteriores da lista
  // não podem alterar um pedido de gravação já enfileirado.
  Future<void> saveCurrentList(List<Product> products) {
    final encodedData = _encodeProducts(products);
    return _ordered((prefs) => _requireWrite(prefs.setString(_currentProductsKey, encodedData)));
  }

  // Carrega uma lista específica e a define como a lista ativa.
  Future<List<Product>> loadListByName(String listName) =>
      _ordered((prefs) async {
        final productsData = prefs.getString(_listPrefix(listName));
        if (productsData == null) return <Product>[];
        final products = _decodeProducts(productsData);
        await _requireWrite(prefs.setString(_currentProductsKey, productsData));
        return products;
      });

  // Salva uma lista nomeada sem mudar automaticamente a lista ativa.
  Future<void> saveListWithName(String listName, List<Product> products, {ListNameCheck? destination}) {
    final encodedData = _encodeProducts(products);
    return _ordered((prefs) async {
      _checkDestination(prefs, listName, destination);
      await _writeNamed(prefs, listName, encodedData);
    });
  }

  // Uma única posição na fila para as duas gravações do mesmo snapshot.
  // As chaves continuam independentes: uma falha parcial não é uma transação.
  Future<void> saveNamedAndCurrent(String listName, List<Product> products, {ListNameCheck? destination}) {
    final encodedData = _encodeProducts(products);
    return _ordered((prefs) async {
      _checkDestination(prefs, listName, destination);
      await _writeNamed(prefs, listName, encodedData);
      await _requireWrite(prefs.setString(_currentProductsKey, encodedData));
    });
  }

  // Retorna os nomes de todas as listas salvas.
  Future<List<String>> getSavedListNames() =>
      _ordered((prefs) async => _readNames(prefs));

  // Deleta uma lista salva pelo nome.
  Future<void> deleteList(String listName) =>
      _ordered((prefs) async {
        await _requireWrite(prefs.remove(_listPrefix(listName)));
        final savedLists = _readNames(prefs);
        savedLists.remove(listName);
        await _requireWrite(prefs.setStringList(_savedListsKey, savedLists));
      });

  Future<void> saveListNames(List<String> names) {
    final snapshot = List<String>.of(names);
    return _ordered((prefs) => _requireWrite(prefs.setStringList(_savedListsKey, snapshot)));
  }
}