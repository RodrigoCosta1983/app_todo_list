# Lista de Compras Inteligente / Smart Shopping List

![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white) ![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white)

Aplicativo Flutter para planejar compras, controlar gastos e conferir documentos fiscais. A evolução atual prioriza armazenamento local, preservação dos dados e comparação de compras com transparência.

> **Marco de desenvolvimento — F2 concluída em 02/12/2026.** A leitura fiscal está homologada em HML Android. Este marco não é uma nova versão publicada na loja de aplicativos.

## Funcionalidades

- Criar, editar, marcar, pesquisar, salvar e reabrir listas de compras.
- Acompanhar o total planejado por preço e quantidade.
- Exportar/importar listas `.lsc` e exportar relatórios CSV e PDF.
- Salvar alterações localmente, com proteção contra colisões e operações concorrentes.
- Ler QR Code de NFC-e do Rio de Janeiro e abrir, mediante ação do usuário, a consulta oficial no navegador.
- Importar PDF fiscal local, extrair itens, unidades, quantidades e preços, e apresentar a conferência dos totais e descontos.
- Importar PDF fiscal já salvo sem internet, sem IA e sem serviço de extração remoto.

## Conferência fiscal: fluxo homologado

`Leitura fiscal → QR Code → consulta oficial → imprimir/salvar como PDF → importar PDF → prévia fiscal`

Também é possível importar um PDF local diretamente. A consulta externa requer internet. A prévia fiscal não altera as listas existentes, não autentica a nota, não automatiza a consulta e não contorna CAPTCHA. A compatibilidade foi demonstrada em três representações de uma NFC-e do RJ (referência, impressão iPhone e impressão Android); outros layouts podem ser rejeitados. A comparação semântica com a lista planejada ainda não foi implementada.

## Arquitetura e ambiente

| Área | Tecnologia / implementação |
|---|---|
| Interface | Flutter / Dart, `TodoListPage` |
| Persistência | `ShoppingListService`, SharedPreferences, JSON |
| Exportação | `pdf`, `csv`, compartilhamento `.lsc` |
| QR e consulta | `mobile_scanner` 7.5.0, `url_launcher` |
| Entrada fiscal | `file_picker`, `read_pdf_text` 0.3.1 (PDFBox Android) |
| Núcleo fiscal | `lib/fiscal/`, validação estrutural e financeira local |

Ambiente homologado: Flutter 3.47.5, Dart 3.13.4, Java 21, Gradle 8.14.7, AGP 8.11.1, Kotlin 2.2.21; Android minSdk 24, compileSdk/targetSdk 36. A versão de referência do projeto é 1.2.7+15; o build 18 é exclusivamente HML isolado. Não se presume homologação nativa iOS; PDFs originados no iPhone foram importados no Android.

## Desenvolvimento

```sh
git clone https://github.com/RodrigoCosta1983/app_todo_list.git
cd app_todo_list
git switch feature/conferencia-inteligente-compras
flutter pub get --enforce-lockfile
flutter analyze
```

Antes de executar ou instalar, confira a identidade do ambiente e utilize apenas dispositivo de teste e dados fictícios. Não substitua o aplicativo oficial por build debug. Testes fiscais direcionados, após a instalação das dependências:

```sh
flutter test test/f2_pdf_parser_v17_test.dart test/f2_pdf_parser_v18_test.dart
```

## Estado do projeto

| Fase | Situação no marco F2 |
|---|---|
| F0 — Auditoria inicial | Concluída |
| F1 — Segurança e preservação dos dados | Concluída |
| F2 — Leitura fiscal e importação | Concluída |
| F3 — Avaliação de inteligência artificial | Não iniciada |
| F4 — Motor de comparação | Pendente |
| F5 — Interface de conferência | Pendente |
| F6 — Histórico e aprendizado | Pendente |
| F7 — Homologação final e publicação | Pendente |

113 casos aprovados acumulados: 40 F1 + 43 provas F2 + 15 V17 + 15 novos V18. Os 15 testes V17 foram repetidos com sucesso na V18 (30/30); os 83 anteriores não foram reexecutados nessa candidata. Não se trata de uma suíte integral executada em uma única versão.

## Documentação

- [Índice técnico](docs/README.md)
- [Estado atual e próxima etapa](docs/codex/CURRENT_WORK.md)
- [F2 — Leitura fiscal, testes e homologação](docs/fiscal/F2_LEITURA_FISCAL_E_HOMOLOGACAO.md)
- [Persistência e preservação](docs/arquitetura/PERSISTENCIA_E_PRESERVACAO.md)

## English summary

Smart Shopping List is a local-first Flutter app for planning purchases, tracking expenses and importing Brazilian consumer-invoice PDFs. The F2 development milestone has been validated in Android HML, including QR scanning, explicit opening of the official RJ tax portal, three PDF representations and offline PDF import. Semantic matching and AI-assisted comparison are planned, not implemented. No production release is implied by this milestone.

---

Desenvolvido por Rodrigo Costa · [GitHub](https://github.com/RodrigoCosta1983) · [LinkedIn](https://www.linkedin.com/in/dev-rodrigo-costa/) · [Site](https://rodrigocosta1983.github.io/rodrigocosta-dev.com/)
