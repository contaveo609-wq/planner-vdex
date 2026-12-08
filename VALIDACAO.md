# Validação da Órbita 0.1.0

Ambiente de execução Linux x64 com Flutter 3.50.2. Banco PostgreSQL 17. Auth GoTrue 2.190.0 e PostgREST 14.10 locais. A infraestrutura descartável usou o esquema de Storage para aplicar a migração. A transferência de imagens requer teste com o serviço completo.

| Cenário do ZIP | Evidência |
| --- | --- |
| Criar, editar e concluir com a mesma conta | Dois clientes Flutter com SQLite executam as operações no Auth e no banco locais. A prova em Android ↔ Windows fica pendente. |
| Progresso parcial, perda de resposta e correção de XP | Casos SQL exercitam XP e idempotência. O teste Flutter descarta uma resposta após o commit e confirma o resultado no outro cliente. |
| Fechar e reabrir offline | O teste Flutter reabre o snapshot com a operação pendente e confirma o envio na reconexão. |
| Timer e bloqueio de tela | Teste de cálculo com instantes UTC e tempo pausado. Bloqueio de um dispositivo Android fica pendente. |
| Dias fixos, meta semanal e intervalo | Testes de domínio e histórico de vigência de regra. |
| Fuso e data civil | Teste de dois fusos no mesmo instante. |
| Edição no mesmo campo e exclusão concorrente | Casos SQL e Flutter com conflito explícito e edição recuperável. |
| Troca de conta e reinstalação | O teste verifica isolamento e carga inicial em um SQLite vazio. Troca pelo sistema operacional e reinstalação real ficam pendentes. |
| Diário, metas, XP e rotina no calendário | Implementado. Validação manual com contas de teste fica pendente. |
| Ativação de desafio e reenvio | Casos SQL verificam reaplicação e rollback do lote inteiro quando um vínculo falha. |
| Treino e valores anteriores | Implementado. Validação manual fica pendente. |
| Recorrência financeira mensal no dia 31 | Testes de fevereiro e março, e entrada de valores em centavos. |
| Pausa e reflexão offline | Implementadas no armazenamento local. Validação manual e transferência de imagem ficam pendentes. |
| Prestígio e reenvio | Caso SQL com confirmação, idempotência e paginação. |
| Instalação limpa, upgrade e recuperação | APK requer validação em dispositivo. EXE requer runner Windows. Recuperação por código requer serviço de e-mail no projeto de teste. |
