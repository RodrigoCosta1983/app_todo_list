# F2 — Leitura fiscal e homologação

**Estado:** concluída em desenvolvimento em 02/12/2026. HML Android 18 homologado; fontes consolidados. Escopo: NFC-e do Rio de Janeiro, não autenticação fiscal.

## Objetivo e contratos

O módulo recebe um QR Code estruturalmente compatível com a consulta oficial RJ ou um PDF local. O QR permite abertura explícita do endereço oficial no navegador; não realiza extração automatizada da página nem contorna CAPTCHA. O PDF pode ser obtido pelo fluxo de impressão/salvamento do navegador. A importação é independente da consulta e não depende de internet quando o arquivo já está disponível localmente.

`FilePicker → leitura limitada do arquivo → arquivo temporário → PDFBox Android → texto por página → SefazRjPdfTextParser → FiscalReceiptCandidate → prévia`

- `nfce_rj.dart`: QR, modelo fiscal e interpretação do texto.
- `pdf_adapter.dart`: leitura nativa, limites e limpeza temporária.
- `fiscal_inputs.dart`: entradas e abertura da consulta.
- `fiscal_camera_page.dart`, `fiscal_preview_page.dart`: câmera e prévia independente da lista.
- `pdf_diag.dart`: diagnóstico agregado, sem registro intencional do texto fiscal bruto. Retido conforme a versão homologada; gate antes da distribuição.

A interpretação preserva linhas repetidas, códigos, descrições, unidades, quantidades decimais e valores monetários. O resumo fiscal exige associação inequívoca dos rótulos e valores; os cálculos usam centavos inteiros. Dados incompletos, duplicados ou ambíguos são rejeitados; divergências reconhecíveis são explicitadas, nunca corrigidas artificialmente. A regra para resumo destacado no formato observado é restrita a pagamento único, troco zero e tributos identificados separadamente. Isso não constitui autenticação da NFC-e nem cobertura de todos os possíveis meios de pagamento/layouts.

## Evolução técnica

| Etapa | Evidência |
|---|---|
| POC01 | 18 testes do núcleo |
| POC02 alternativa | 9 testes simulados do adaptador; `read_pdf_text` 0.3.1 escolhido |
| POC03 | 11 testes simulados das entradas; `mobile_scanner` 7.5.0 |
| POC04 | 5 testes de integração simulada |
| HML 15/16 | Câmera/consulta aprovadas; diagnóstico confirmou extração nativa e rejeição do layout |
| HML 17 | 15 testes Dart aprovados; dois formatos aprovados fisicamente |
| HML 18 | 15 novos testes + 15 regressões V17 aprovados, análise estática sem apontamentos e build debug aprovado |

A V17 reconheceu ordem visual e textual, quebras entre campos/páginas e resumo destacado. A V18 acrescentou a variante de impressão Android em que a coluna financeira aparece deslocada e inclui tributos informativos, sem somá-los ao pagamento. Não houve troca de dependências nessa correção.

## Homologação física

No Motorola One Fusion (Android 11/API 30), aplicativo HML separado, mesmo certificado e UID nas atualizações. O aplicativo oficial permaneceu fora das operações. Foram confirmadas pelo proprietário a importação de três representações da mesma NFC-e RJ e a leitura do PDF Android em modo avião. Na nota de referência, 79/79 linhas e conciliação de valores, desconto e total pago sem divergência estrutural. Não se publicou o documento original, sua chave fiscal ou identificadores de pagamento.

## Testes e evidências

40 casos da F1 + 43 casos POC F2 + 15 novos V17 + 15 novos V18 = 113 aprovações acumuladas. A V18 executou somente 30 casos (15 regressões e 15 novos); os 83 anteriores permanecem como evidências históricas, não uma suíte integral da V18. A homologação manual é independente da contagem automatizada.

Os testes direcionados da V17/V18 e fixtures com nomes/códigos de produtos fictícios e valores numéricos de referência estão em `test/`. Os relatórios completos, arquivos fiscais originais e outros testes isolados permanecem no arquivo operacional privado. A reprodução dos testes requer o ambiente Flutter/Dart e o lockfile homologados.

```sh
flutter test test/f2_pdf_parser_v17_test.dart test/f2_pdf_parser_v18_test.dart
```

## Limites e pendências

- Não alterar as listas existentes ao importar nota. Comparação, associação semântica, histórico e aprendizado são fases futuras.
- Importação depende de PDF com texto e layout suportado; sem OCR ou promessa de compatibilidade universal.
- Internet necessária para consulta oficial, não para importação local homologada.
- Antes da publicação: tratar diagnóstico temporário, validar preservação de dados do aplicativo oficial, identidade de assinatura e testes de distribuição. Avisos de compatibilidade futura do Gradle/AGP/Kotlin ficam registrados; não atualizar dependências sem necessidade e autorização.
