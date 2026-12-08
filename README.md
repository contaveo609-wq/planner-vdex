# Órbita

Planner pessoal em português do Brasil. Flutter para Android e Windows. SQLite no dispositivo. Supabase Auth, PostgREST, Postgres e Storage para a conta compartilhada.

## Abrir o app

- No Android ARM64, instale o APK da entrega. Selecione **Experimentar com dados de exemplo** para conhecer o app com dados locais.
- Para usar a mesma conta em dois dispositivos, conecte os dois ao mesmo projeto Supabase e entre com o mesmo e-mail. Informe somente a URL HTTPS do projeto e a chave publicável ou `anon`.
- As preferências opcionais ficam em **Conta e preferências**. Nessa tela você escolhe o fuso, muda o tema, abre o tour e aciona a sincronização.
- Os dados de exemplo têm armazenamento próprio. Use **Sair ou trocar de conta** para voltar ao login.

## Configurar o projeto Supabase

1. Use um projeto dedicado à Órbita.
2. Instale a CLI do Supabase. Para desenvolvimento, rode `supabase start`. Para um projeto hospedado, rode `supabase link --project-ref SEU_PROJETO` e `supabase db push`. A migração cria as funções, a fila de alterações, o livro de XP e o bucket privado.
3. Se o projeto exigir confirmação de e-mail, configure o template de confirmação em Auth. Configure também o template de recuperação. Copie os HTMLs de [supabase/templates](supabase/templates), que usam o código `{{ .Token }}`. A configuração de desenvolvimento permite cadastro sem confirmação para os testes locais.
4. Use **Conectar Supabase** na primeira execução. Se preferir incluir a configuração pública no build, copie [config/supabase.example.json](config/supabase.example.json) para `config/supabase.local.json` e passe `--dart-define-from-file=config/supabase.local.json` ao Flutter.

## Compilar

Use Flutter **3.50.2** e o Dart **3.14.2** incluído. Mantenha o `pubspec.lock` do repositório.

### Android

Instale JDK 17 ou 21, Android SDK 36 e NDK 28.2.13676358. Aceite as licenças com `flutter doctor --android-licenses`.

```sh
flutter pub get
flutter build apk --release --target-platform=android-arm64
```

O APK sai em `build/app/outputs/flutter-apk/app-release.apk`. Omita `--target-platform` para gerar um APK universal. O build de teste usa a chave de depuração do Android. Para distribuição, configure a assinatura de produção no Gradle. Para instalar uma atualização sobre a anterior, use a mesma chave, o mesmo ID do pacote e um código de versão maior.

### Windows

Use Windows 10 2004 ou Windows 11 x64, Flutter 3.50.2, Visual Studio com **Desktop development with C++**, o SDK do Windows e o Inno Setup 6. Execute no PowerShell.

```powershell
./packaging/build-windows.ps1 -Smoke
```

O script gera o instalador em `dist`, inclui as DLLs redistribuíveis do Visual C++ na pasta do app e calcula SHA-256. O parâmetro `-Smoke` instala silenciosamente e verifica a inicialização. O instalador preserva os dados no diretório de suporte do usuário. O workflow [Instalador Windows](.github/workflows/windows.yml) roda o mesmo script em `windows-2025` e publica o EXE como artefato. Configure Authenticode antes de distribuir um build assinado.

## Dados locais e sincronização

O SQLite guarda um snapshot por projeto e conta com registros confirmados, cursor, fila e imagens abertas. Uma gravação inclui a fila e os dados a exibir offline. O app tenta enviar mudanças ao abrir, voltar ao primeiro plano, recuperar a rede, receber uma sessão renovada e a cada 30 segundos enquanto está aberto. Também há tentativa manual e recarga completa que preserva a fila.

Cada operação tem UUID. A confirmação, o ajuste no livro de XP e a mudança visível ao outro dispositivo compartilham uma transação. Um lock por conta dá ao cursor ordem de confirmação. Campos alterados em paralelo são mesclados quando independentes. Se o mesmo campo divergir, a tela de conflitos mostra as duas versões. Se o registro foi excluído, a edição pode ser guardada como recuperável com outra identidade.

A data de checklist, diário, metas, rotina ou finanças é civil. O fuso da conta define **Hoje**. Temporizadores usam instantes UTC e acumulam apenas o tempo em andamento. A interface mostra XP local pendente e XP confirmado no painel.

## Pontuação

A política inicial é a versão 1. Checklist completo vale 10 XP. Quantidade e duração usam a parte inteira da fração da meta, limitada a 10 XP. Meta finalizada vale 20, 40 ou 60 XP. Diário preenchido vale 5 XP, treino válido vale 10 XP e ativação de desafio vale 30 XP. Corrigir um registro altera os pontos da mesma origem. Cada 100 XP sobe um nível. O nível 30 começa em 2.900 XP. O prestígio confirmado inaugura um ciclo e preserva os anteriores.

## Verificar

```sh
flutter analyze
flutter test
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -f supabase/tests/protocol.sql
```

Para habilitar o teste Flutter com dois clientes reais, passe `--dart-define=ORBITA_TEST_URL=URL` e `--dart-define=ORBITA_TEST_KEY=CHAVE_PUBLICA`. Use um projeto descartável com cadastro por senha sem confirmação. O teste cria duas contas de teste.

Veja [VALIDACAO.md](VALIDACAO.md) para a matriz da entrega.
