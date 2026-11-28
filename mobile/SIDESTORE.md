# Apps Moebios no SideStore

## Fonte

Adicione esta URL em **Sources** no SideStore:

`https://app.moebiosenergy.com.br/sidestore/source.json`

Atalho para abrir a fonte no SideStore:

`sidestore://source?url=https%3A%2F%2Fapp.moebiosenergy.com.br%2Fsidestore%2Fsource.json`

A URL da fonte é pública e não exige login. Quem obtiver o endereço poderá consultar o JSON e baixar os IPAs publicados. O painel Laravel continua em repositório privado; o app nativo é espelhado em um repositório público que contém só `mobile/` e os scripts de publicação (veja abaixo). Os IPAs e APKs ficam em armazenamento separado na VPS, sem serem anexados a releases ou artifacts do GitHub. A mesma fonte aceita vários apps, identificados pelo bundle ID lido do `Info.plist`; cada app conserva suas próprias versões e ícones.

## Instalação e publicação

### Onde o app é compilado

O repositório principal (`arthur-moebios/felicity-panel`) é privado e não compila o app: os workflows ficam em `mobile/ci/`, fora de `.github/workflows/`, e portanto não executam ali. Os builds rodam no espelho **público** `arthur-moebios/moebios-energy-app` (branch `main`), que recebe só `mobile/` e os scripts de publicação. O espelho não tem histórico do principal nem segredos no código: assinatura e credenciais de publicação ficam nos GitHub Secrets e Variables do espelho.

Workflows (em `mobile/ci/`, copiados para `.github/workflows/` do espelho):

- **Moebios Energy Flutter checks** (`mobile-flutter-checks.yml`): a cada push na `main` do espelho, em pull requests e manualmente. Testa o publicador SideStore, confere `dart format`, `flutter analyze` e `flutter test`, e compila (sem assinar e sem publicar) um APK ARM64 e um app iOS para provar que o build fecha.
- **Moebios Energy native mobile release** (`mobile-release.yml`): somente por execução manual (`workflow_dispatch`) na `main` do espelho. Não existe gatilho de tag, push ou pull request, e todos os jobs exigem `github.repository == 'arthur-moebios/moebios-energy-app'`.
- **APK só ARM64**: quando o build pede só ARM64 (`--target-platform android-arm64`, como nas duas workflows), o `defaultConfig` de `android/app/build.gradle.kts` restringe `ndk.abiFilters` a `arm64-v8a`; em qualquer outro build (emulador, `flutter run`) vale a lista padrão do Flutter. O filtro no buildType `release` não bastava: ele só soma à lista do `defaultConfig`. As duas workflows conferem no APK compilado que `lib/` só tem `arm64-v8a` e falham se aparecer outra ABI; o `applicationId`, a assinatura e a versão não mudam.

### Toda mudança em `mobile/` termina em release

1. **Commit e push** no principal (`origin/main`).
2. **Espelhamento**: `./.github/scripts/publicar-repo-app.sh` (opcional `--dry-run` e `[ref]`). Publica o commit `HEAD`, não a árvore de trabalho; recusa um commit que ainda não está em `origin/main` e qualquer arquivo ou padrão que pareça segredo.
3. **Checks**: aguarde **Moebios Energy Flutter checks** ficar verde: `gh run list -R arthur-moebios/moebios-energy-app` e `gh run watch -R arthur-moebios/moebios-energy-app`.
4. **Release (APK + IPA)**: confira a última versão em `https://app.moebiosenergy.com.br/sidestore/source.json` e execute, com versão maior e notas em português para o usuário final:

   ```sh
   gh workflow run mobile-release.yml -R arthur-moebios/moebios-energy-app --ref main \
     -f release_version=X.Y.Z -f release_notes="O que mudou para o usuário"
   ```

5. **Conferência**: `source.json` deve listar a versão nova no topo e `latest.apk` deve baixar por HTTPS; o próprio workflow baixa os pacotes públicos e compara bytes, tamanho, SHA-256, tipo e cabeçalho de cache com o que foi compilado.

O release sempre compila e publica **APK e IPA** juntos. O job de release valida, nesta ordem: testes do publicador, formato e limites da versão, ordem de publicação contra o `source.json` e o `latest.json` do APK, análise e testes Flutter, o APK (ID `com.moebiosenergy.mobile`, versão e build, assinatura válida e impressão digital SHA-256 do certificado igual à do app já instalado), o IPA (`CFBundleIdentifier`, `CFBundleShortVersionString`, `CFBundleVersion` e iOS mínimo lidos do `Info.plist`) e só então envia os pacotes pelo SSH restrito. O servidor grava os arquivos versionados e só depois troca `source.json` e `latest.apk` atomicamente, em publicações serializadas, rejeitando versão repetida com bytes diferentes e qualquer publicação fora de ordem.

### Número de build

O build (Android `versionCode` e iOS `CFBundleVersion`) é derivado só da versão: `major * 1.000.000 + minor * 1.000 + patch`. Exemplos: `1.1.0` vira `1001000`; `1.2.0` vira `1002000`. Ele cresce junto com a versão, não depende do número de execução do workflow (que recomeça em 1 num repositório novo) e já supera o build `4` da versão `1.0.1` publicada antes do espelho. Limites: `minor` e `patch` até 999 e `major` até 2100. A versão tem de ser estritamente maior que a publicada.

### Segredos e variáveis do espelho

Secrets (valores nunca vão para o repositório nem para o chat): `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD` (assinatura de release; a chave precisa ser sempre a mesma para o Android aceitar atualizações) e `SIDESTORE_DEPLOY_SSH_KEY` (chave de publicação restrita ao receptor da VPS).

Variables: `SIDESTORE_DEPLOY_HOST`, `SIDESTORE_DEPLOY_PORT`, `SIDESTORE_DEPLOY_USER` e `SIDESTORE_DEPLOY_HOST_KEY` (obrigatórias para publicar), e `FIREBASE_API_KEY`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_PROJECT_ID`, `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_APP_ID` (opcionais: sem elas o app compila sem Firebase, como nos releases anteriores).

Cópia local das credenciais fora do Git: keystore e senhas em `/var/backups/felicity-panel/mobile-signing/` e chave de publicação em `/root/.local/share/moebios-energy-mobile/sidestore-deploy-key`, ambos só para o root. No receptor da VPS, a chave pública está em `/var/lib/sidestore-pub/.ssh/authorized_keys` com o prefixo `restrict,command="/usr/local/sbin/sidestore-receive"`, que só aceita um pacote SideStore ou Android por conexão.

### Android: instalar o APK pelo navegador

O APK assinado fica em um endereço estável e público:

`https://app.moebiosenergy.com.br/sidestore/apps/android/com.moebiosenergy.mobile/latest.apk`

O APK versionado fica em `/sidestore/apps/android/com.moebiosenergy.mobile/{versão}/{build}.apk`. O binário nessas URLs não exige autenticação: qualquer pessoa com o endereço pode baixá-lo. O site só oferece o botão Android depois de confirmar que o APK durável está disponível; ele não sugere instalar o site como PWA nem adicionar à tela inicial, e o app não é distribuído pelo Google Play.

No Android, abra o endereço em HTTPS no navegador, baixe o APK e confirme a instalação. Na primeira vez o sistema pede para permitir **instalar apps desconhecidos** a partir do navegador usado (Configurações do Android, em Apps especiais ou Segurança); depois disso as atualizações baixadas do mesmo endereço instalam por cima, sem perder dados, porque o ID `com.moebiosenergy.mobile` e a assinatura são os mesmos. Não há atualização automática em segundo plano.

### iPhone: SideStore

Adicione uma vez a fonte `https://app.moebiosenergy.com.br/sidestore/source.json` (atalho: `sidestore://source?url=https%3A%2F%2Fapp.moebiosenergy.com.br%2Fsidestore%2Fsource.json`). Depois de uma publicação, atualize a fonte no SideStore e confirme a atualização do app. **Atualizar o app e renovar a assinatura são operações diferentes**: publicar uma versão não renova a assinatura de sideload do iPhone, e renovar a assinatura não instala versão nova. Nada disso acontece em silêncio em segundo plano.

### Rollback

O servidor preserva todas as versões já publicadas e rejeita publicação fora de ordem; por isso não se "volta" um número de versão. Para reverter um defeito: (1) no principal, desfaça a mudança com `git revert` e faça o push; (2) espelhe o commit corrigido com `./.github/scripts/publicar-repo-app.sh`; (3) publique com uma versão maior que a defeituosa (por exemplo `1.2.1` depois de `1.2.0`). Usuários que ainda estão na versão defeituosa recebem a nova pela atualização normal; as versões antigas continuam baixáveis pelos endereços versionados. Se o `source.json` publicado ficar errado, o publicador recusa sobrescrever um catálogo inválido; nesse caso faça uma cópia do arquivo atual em `/var/lib/moebios-sidestore/.backups/` e corrija a entrada do app na VPS (os IPAs e APKs versionados em `/var/lib/moebios-sidestore/apps/` não são apagados por nenhuma publicação) antes da próxima publicação.

## Adicionar outro app à mesma fonte

O receptor aceita um bundle ID novo sem apagar nem misturar o histórico do app de energia. Para cada app adicional, o pipeline que produz o IPA deve empacotar o arquivo e seu ícone PNG com o publicador desta integração e enviar o pacote pelo SSH restrito. O `CFBundleIdentifier`, a versão e o build sempre vêm do `Info.plist`; o publicador exige `--developer-name` e `--app-description`, e aceita `--app-name`, `--app-subtitle` e `--app-category`. O servidor grava o IPA e o ícone em caminhos separados por bundle ID e versão e só então publica a entrada desse app no JSON.

Exemplo do empacotamento no workflow do app:

```sh
python3 .github/scripts/sidestore.py package \
  --ipa "$IPA_PATH" \
  --icon "$APP_ICON_PNG" \
  --output "$RUNNER_TEMP/sidestore-deploy.tar" \
  --expected-version "$RELEASE_VERSION" \
  --release-notes "$RELEASE_NOTES" \
  --developer-name "Nome do desenvolvedor" \
  --app-description "Descrição revisada do app" \
  --app-name "Nome do app"
```

O workflow deste repositório publica o app de energia. Ele não busca artifacts de outros repositórios automaticamente. O inventário atual não encontrou outro pipeline Moebios que gere IPA; os candidatos encontrados produzem APK, não têm projeto iOS ou geram um utilitário desktop. Quando um repositório adicional passar a gerar IPA, seu próprio workflow deverá incluir uma cópia versionada e revisada do publicador e usar o mesmo transporte restrito. Isso evita conceder a workflows externos acesso ao código privado completo deste projeto. Nenhum app extra entra na fonte até haver um IPA real e metadados revisados. O job de publicação usa o secret `SIDESTORE_DEPLOY_SSH_KEY` e as variáveis `SIDESTORE_DEPLOY_HOST`, `SIDESTORE_DEPLOY_PORT`, `SIDESTORE_DEPLOY_USER` e `SIDESTORE_DEPLOY_HOST_KEY`; elas devem ser configuradas no repositório que gera o IPA sem compartilhar valores pelo chat.

## Atualizar no iPhone

Depois de adicionar a fonte, abra a área de apps do SideStore e consulte as atualizações disponíveis. O SideStore pode apresentar a nova versão para instalação; confirme a atualização no próprio app. A fonte usa cache curto para que uma publicação recente seja percebida sem depender de cache longo do navegador ou da CDN.

Atualizar o aplicativo e renovar a assinatura são operações diferentes. Uma atualização instala uma nova versão do IPA; o ciclo de assinatura/refresh do SideStore continua sendo necessário conforme o estado de assinatura do dispositivo. A fonte não promete instalação silenciosa ou atualização em segundo plano.

## Identidade do aplicativo

O bundle identifier do app de energia é `com.moebiosenergy.mobile`, igual ao IPA já instalado. As versões e builds listados na fonte são conferidos contra `CFBundleShortVersionString` e `CFBundleVersion` do IPA. O pipeline mantém o build iOS sem assinatura; o SideStore assina o aplicativo no dispositivo conforme seu funcionamento normal. Não são enviados certificados Apple, credenciais Apple ou arquivos de pairing.
