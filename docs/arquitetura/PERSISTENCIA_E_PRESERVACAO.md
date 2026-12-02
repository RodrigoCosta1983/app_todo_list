# Arquitetura — Persistência e preservação dos dados

**Marco F2 — 02/12/2026.**

## Base funcional

`main.dart → TodoListPage → ShoppingListService → SharedPreferences`

A lista atual usa `current_products`, o índice de listas salvas usa `saved_lists_keys` e cada lista nomeada usa `list_<nome>`. Os registros preservam UUID, descrição, status, valor, quantidade e data. A representação legada usa valor `double` e quantidade inteira; o novo núcleo fiscal possui contrato próprio para decimais e centavos. Não modificar silenciosamente o contrato legado.

Não ativar `TodoListProvider` antigo, nem a migração V6 ou alterar suas chaves (`products`, `savedLists`, `migration_v6_bulletproof_done`) sem autorização e prova de preservação. O formato `.lsc` representa uma lista, não backup integral de todos os dados.

## F1 — Correções aplicadas

| Correção | Finalidade |
|---|---|
| P04 | Serializar gravações e capturar snapshots, tratar falhas e concorrência |
| P03 | Preservar listas vazias nomeadas e separar limpeza de contexto de exclusão |
| P05 V2 | Proteger colisões de nomes, inclusive órfãos; substituição explícita |
| P06 | Proteger importação diante de alterações pendentes, duplicações de eventos e cancelamentos |
| P01 | Criar lista vazia preservando a anterior e o contexto atual |
| P02 | Persistir importação nomeada e lista atual de forma coordenada |

A fila e o tratamento de falhas reduzem riscos, mas SharedPreferences não oferece uma transação atômica entre todas as chaves. Foram aprovados 40 casos F1 com dados fictícios; não se garante ausência de falhas em todos os cenários.

## Separação fiscal

O fluxo F2 produz uma prévia fiscal independente e não escreve nas listas existentes. A futura conferência deverá trabalhar sobre cópia congelada da lista planejada e preservar os dados fiscais de origem. IA, se aprovada em etapa futura, será apenas auxiliar de associação semântica. Cálculos financeiros e quantidades pertencem ao motor determinístico; ambiguidades exigem revisão manual.

## Preservação operacional

Backup e recuperação do projeto local foram ensaiados, com SHA-256 e preservação da base Git. Evidências e backups privados não são publicados. Um backup no mesmo disco físico não protege contra perda desse disco. O backup/restauração dos dados reais Android e a prova criptográfica da identidade da assinatura oficial permanecem pendentes antes de distribuição. HML usa identidade separada; não instalar sobre o aplicativo oficial, não limpar dados, não desinstalar nem restaurar sem autorização específica.
