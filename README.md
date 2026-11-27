# Moebios Energy — app nativo

Espelho público do app Flutter (`mobile/`) e dos workflows de build do
**Moebios Energy** (`com.moebiosenergy.mobile`). O desenvolvimento acontece no
repositório principal (privado, com o painel Laravel); este repositório recebe
uma cópia do app a cada publicação para rodar os builds Android/iOS no GitHub
Actions e publicar no SideStore da Moebios.

Não contém segredos nem o painel: a assinatura Android e as credenciais de
publicação ficam nos GitHub Secrets deste repositório. O release só sai por
execução manual do workflow *Moebios Energy native mobile release* na branch
`main`; pull requests e forks apenas rodam as verificações.
