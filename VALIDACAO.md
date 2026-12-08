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
| Diário, metas, XP e rotina no calendário | Exercitado no navegador com dados de exemplo. Validação com conta hospedada fica pendente. |
| Ativação de desafio e reenvio | Ativação via interface cria uma tarefa e uma meta. Casos SQL verificam reaplicação e rollback do lote inteiro quando um vínculo falha. |
| Treino e valores anteriores | Ficha, registro de séries, XP e carga da sessão anterior exercitados no navegador. |
| Recorrência financeira mensal no dia 31 | Testes de fevereiro e março, e entrada de valores em centavos. |
| Pausa e reflexão offline | Início e pausa do temporizador exercitados no modo local. Reflexão e transferência de imagem ficam pendentes de validação. |
| Prestígio e reenvio | Caso SQL com confirmação, idempotência e paginação. |
| Instalação limpa, upgrade e recuperação | Instalação limpa e atualização de ensaio passaram no Windows e no emulador Android API 35. O Windows manteve o snapshot SQLite. O Android reabriu os dados de exemplo após atualizar do código de versão 1 para 2. Recuperação por código requer serviço de e-mail no projeto de teste. |

## Execuções e assinatura

- Flutter Analyze sem ocorrências. Seis testes Flutter passaram, incluindo integração entre dois clientes e SQLite com Auth e PostgREST locais.
- Cenários SQL passaram no PostgreSQL 17. A prévia verificou criação de tarefa e persistência em 1366 px e 390 px.
- APK universal Android 7.0 ou superior. Instalação e atualização testadas no emulador x86-64. Pacote `br.app.orbita.orbita`, versão 0.1.0, código 2. Assinatura de teste verificada pelo apksigner.
- Instalador Windows x64 versão 0.1.0. Empacotado com Inno Setup. Sem Authenticode de produção. A atualização de ensaio usa um instalador anterior criado com o mesmo aplicativo.
- Logs de [build Android](https://github.com/contaveo609-wq/planner-vdex/actions/runs/47962578382), [instalação Windows](https://github.com/contaveo609-wq/planner-vdex/actions/runs/47962904979) e [atualização Windows](https://github.com/contaveo609-wq/planner-vdex/actions/runs/47963586170).
- O projeto de nuvem hospedado e o ensaio entre Android e Windows com a mesma conta ficam pendentes.

## SHA-256

```
8f0bb352f50474ef1674b889362f1d6f716e600fb25cc5bf37b07bfe336a26c1  Orbita-0.1.0-Android.apk
8590939635e457ace88ac3527b295c628c1ed476465d77e48edf318a6520ab3a  Orbita-0.1.0-Windows-x64.exe
```
