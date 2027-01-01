# EAR · Vínculo com a Microsoft 365

A EAR se liga à Microsoft 365 da empresa pelos SDKs oficiais da Microsoft: **MSAL** (conexão da conta) e **Microsoft Graph** (os serviços). Uma conexão por pessoa libera, ao mesmo tempo, todos os serviços que a empresa ligar.

## O que fica disponível

| Serviço | O que a EAR faz | Onde |
|---|---|---|
| **OneDrive e SharePoint** | Salva a planilha da tela (`.xlsx`) na nuvem da empresa, pronta para abrir no Excel. Vai para `EAR/<obra>/<tela>/`, no OneDrive de quem salvou ou nos arquivos do canal do Teams. | Botão **Microsoft**, no alto de todas as telas |
| **Outlook · e-mail** | Envia e-mail pela caixa de quem enviou (fica nos itens enviados da pessoa), com a planilha da tela anexada. Acima de 3 MB, a planilha é salva na nuvem e o e-mail segue com o link. | Botão **Microsoft** |
| **Outlook · calendário** | Agenda compromisso com convidados e, se pedido, cria a reunião do Teams. | Botão **Microsoft** |
| **Teams** | Publica aviso no canal escolhido pela empresa, com a planilha da tela nos arquivos do canal. | Botão **Microsoft** |
| **Entrar com Microsoft** | Botão na tela de entrada, ao lado do e-mail e senha (opcional; ver abaixo). | Tela de entrada |

A “planilha da tela” é a mesma do botão **Excel**: as tabelas que estão na tela (ou na janela aberta), uma aba por tabela.

Tudo o que sai fica registrado em **Microsoft 365 › Envios** (quem, quando, serviço, tela, obra, destino e arquivo). O registro não se altera nem se apaga.

## Quem faz o quê

| Quem | O quê |
|---|---|
| Administrador do Microsoft 365 da empresa | Cadastra o aplicativo no portal da Microsoft, uma vez (passo a passo abaixo e na própria tela). |
| Quem tem acesso total na EAR | Informa os dois identificadores em **Microsoft 365 › Configuração**, liga os serviços, escolhe a pasta e o canal do Teams. |
| Cada pessoa | Conecta a própria conta em **Microsoft 365 › Minha conexão** (ou no primeiro uso do botão Microsoft). |

O apontador e quem tem acesso somente de consulta não têm o botão: não enviam nada para fora.

## Cadastro do aplicativo na Microsoft (uma vez)

Em **entra.microsoft.com**, com uma conta de administrador:

1. **Registros de aplicativo** (App registrations) › **Novo registro**.
2. Nome: `EAR DAS Engenharia`. Tipos de conta com suporte: **Somente contas neste diretório organizacional** (locatário único).
3. URI de redirecionamento: plataforma **Aplicativo de página única (SPA)**, endereço `https://erp-das-engenharia.onrender.com/microsoft.html`.
4. **Registrar**. Copiar o **ID do aplicativo (cliente)** e o **ID do diretório (locatário)** para a tela de configuração da EAR.
5. **Permissões de API** › Adicionar uma permissão › Microsoft Graph › **Permissões delegadas**:

   | Serviço | Permissões |
   |---|---|
   | Conta (sempre) | `User.Read` |
   | OneDrive e SharePoint | `Files.ReadWrite.All` |
   | E-mail | `Mail.Send` |
   | Calendário | `Calendars.ReadWrite` |
   | Teams | `Team.ReadBasic.All`, `Channel.ReadBasic.All`, `ChannelMessage.Send`, `Files.ReadWrite.All` |

6. **Conceder consentimento do administrador**. Sem isso, cada pessoa aprova as permissões ao conectar; se a empresa bloqueia o consentimento de usuários, este passo é obrigatório.
7. Não criar segredo de cliente para este vínculo: a conexão de página única não usa segredo.

A tela **Microsoft 365 › Configuração** mostra o endereço de retorno e a lista de permissões já prontos para copiar, conforme os serviços ligados.

O mesmo passo a passo, escrito para a DAS Engenharia e com a identidade da Drap, está em `docs/microsoft-365-cadastro-cliente.pdf` (texto em `docs/microsoft-365-cadastro-cliente.md`; para gerar de novo, `node gerar.cjs microsoft` em `scripts/documentos`).

Todas as permissões são **delegadas**: a EAR só faz, em nome de cada pessoa, o que a conta dela já pode fazer na Microsoft. Não há acesso de aplicativo (sem usuário) a caixas de correio nem a arquivos.

## Entrar na EAR com a conta Microsoft (opcional)

Quem liga é o serviço de contas da plataforma (Supabase), não a tela da EAR. O botão aparece sozinho na entrada quando o provedor está ligado.

1. No mesmo aplicativo: **Autenticação** › Adicionar uma plataforma › **Web**, endereço `https://wouuexgifavlkppwtjdv.supabase.co/auth/v1/callback`.
2. **Certificados e segredos** › Novo segredo do cliente. Copiar o campo **Valor** (aparece uma única vez) e anotar o vencimento.
3. **Manifesto**: incluir a declaração opcional `xms_edov` (e `email`) no token de identificação. Ela diz à plataforma se o e-mail informado pela Microsoft foi verificado. **Sem ela, não ligar a entrada**: um diretório da Microsoft pode informar um e-mail que não é dele, e a plataforma junta contas pelo e-mail.
4. No painel do Supabase: **Authentication › Sign In / Providers › Azure**: ligar, informar o ID do aplicativo, o Valor do segredo e, em *Azure Tenant URL*, `https://login.microsoftonline.com/<ID do diretório>`.

O segredo é digitado direto no painel do Supabase. Não vai por conversa, por e-mail nem para o repositório.

Como fica o acesso:

- Quem entra pela primeira vez com a conta Microsoft fica **aguardando liberação** do setor e das obras, como qualquer conta nova.
- O link de convite e a reserva de superadministrador valem só para a conta criada com e-mail e senha.
- A verificação em duas etapas da EAR continua valendo depois da entrada com Microsoft.

## Segurança

- **Sem segredo no navegador nem no banco.** A conexão usa o fluxo de código de autorização com PKCE, próprio de aplicativo de página única. O ID do aplicativo e o do diretório são públicos por natureza.
- **A senha da pessoa é digitada na Microsoft.** A EAR não a vê.
- **A credencial fica no navegador de quem conectou**, guardada (cifrada) pelo SDK. Não vai para o banco da EAR.
- **A conexão vale para o usuário da EAR que a fez.** Ao sair da EAR, ou quando outro usuário entra no mesmo navegador, a credencial é apagada.
- **A página `/microsoft.html`** é a página de retorno exigida pelo SDK: só repassa a resposta da Microsoft à janela que pediu a conexão. Ela nunca é servida da cópia para uso sem internet.
- **Configuração** só por quem tem acesso total, com tudo na auditoria. O banco recusa identificador fora do formato.
- Para cortar o acesso de uma pessoa de imediato, o administrador revoga as sessões dela (ou o aplicativo) no portal da Microsoft.

## Como ampliar depois

- **Ligar ou desligar um serviço**: caixa de seleção em Configuração. A lista de permissões pedidas muda junto.
- **Outra permissão do Microsoft Graph** (Planner, listas do SharePoint, etc.): campo *Permissões adicionais*, sem mexer no sistema. Ela passa a ser pedida na conexão de cada pessoa.
- **Serviço novo no botão Microsoft**: acrescentar em `SERVICOS` (`src/lib/ms.js`), a chamada em `src/lib/microsoft.js` e a ação em `src/lib/MenuMicrosoft.jsx`.

## Onde está no código

| Arquivo | Papel |
|---|---|
| `src/lib/ms.js` | Parte leve: lê a configuração, diz quais serviços estão ligados, cuida do vínculo da pessoa e baixa o SDK só quando alguém usa. |
| `src/lib/microsoft.js` | MSAL + Microsoft Graph: conexão, arquivos, e-mail, calendário, Teams e tradução dos erros. |
| `src/lib/MenuMicrosoft.jsx` | Botão Microsoft do cabeçalho. |
| `src/pages/Microsoft.jsx` | Tela Microsoft 365 (conexão, configuração, contas e envios). |
| `microsoft.html` | Página de retorno da conexão. |
| `supabase/migrations/0156_vinculo_microsoft.sql` | Tabelas `microsoft_contas` e `microsoft_envios`, validação da regra `microsoft`. |
| `supabase/migrations/0157_microsoft_permissoes.sql` | Permissões das duas tabelas restritas ao necessário. |
| `tests/aceite_microsoft.sql` | Teste de aceite do banco. |

O SDK da Microsoft (cerca de 350 KB) não entra na carga inicial do sistema nem na cópia para uso sem internet.

## O que foi conferido

- Banco: teste de aceite (quem grava, quem lê, registro que não se apaga, primeira entrada com Microsoft).
- Telas: ensaio no navegador com a Microsoft **simulada** (respostas no formato documentado): conexão pela janela, os quatro serviços, registros, mensagens de erro, perfis e celular.
- **Não foi possível testar contra a Microsoft de verdade**: depende do cadastro do aplicativo no diretório da empresa. O primeiro uso real deve começar por **Minha conexão › Testar os serviços**, que só consulta a conta e não envia nada.
