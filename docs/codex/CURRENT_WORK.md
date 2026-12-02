# CURRENT_WORK — Lista de Compras

**Marco:** F0, F1 e F2 concluídas em desenvolvimento. F3 não iniciada. Data de referência: 02/12/2026.

**Branch de desenvolvimento:** `feature/conferencia-inteligente-compras`. Preservar `master` e o aplicativo oficial. Referência histórica anterior às correções: `aee1159ceb2e878165e87ffc9b4388e32088db88`.

## Estado validado

- F1: seis correções de persistência e importação, 40 casos aprovados em ambiente isolado.
- F2: 43 casos nas provas de conceito, 15 novos na V17, 15 novos na V18; regressões V17 novamente aprovadas na V18 (30/30).
- HML 18: leitura QR, abertura explícita da consulta oficial, importação dos três PDFs de uma NFC-e e leitura local offline confirmadas. Os fontes fiscais homologados foram incorporados à branch, com backup e verificação de integridade.
- Não houve publicação da nova versão do app. Não houve validação de autenticidade fiscal nem de todos os layouts possíveis.

## Regras para continuidade

- Ler a governança operacional local antes de intervir. Respeitar autorizações por etapa; não tocar na master, produção, dados reais, assinatura ou dispositivos sem escopo específico.
- Reutilizar evidências; não repetir auditorias ou suítes completas sem motivo concreto.
- Preservar fluxo `main.dart → TodoListPage → ShoppingListService`, UUIDs, chaves atuais e legadas, e compatibilidade `.lsc`. Não ativar o Provider antigo ou migração V6.
- Não inserir dados fiscais reais, segredos, PDFs de compras, APKs, arquivos de assinatura ou relatórios privados em commits.
- Não utilizar `git add .`, force push, reset, clean, stash, rebase ou merge sem decisão específica. Stage por arquivo, revisão de diff e checkpoint na branch de desenvolvimento.
- Antes de qualquer distribuição: restringir/remover diagnóstico temporário e homologar a alteração; comprovar backup/restauração dos dados do Android oficial e identidade criptográfica de assinatura oficial. A redundância física do backup local permanece pendente.

## Próxima fase — F3 (planejada, não autorizada/iniciada neste marco)

Avaliar assistência semântica para associar descrições genéricas da lista a itens fiscais. Priorizar motor determinístico e revisão manual. Avaliar Gemini Free somente após confirmar disponibilidade, cotas, custos, privacidade e arquitetura de proteção de credenciais. Não contratar modalidade paga, inserir chaves no APK, enviar nota integral ou dados fiscais sensíveis, nem tornar a leitura local dependente de rede. IA não altera quantidades, valores ou produtos originais; os cálculos pertencem ao motor local. Não iniciar implementação sem autorização própria.

F4: comparação determinística; F5: interface; F6: histórico e aprendizado de associações confirmadas; F7: homologação final e eventual publicação.
