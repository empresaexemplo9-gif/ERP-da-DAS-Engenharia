# EAR · Vínculo com a Microsoft 365

A EAR se liga à Microsoft 365 da empresa pelos SDKs oficiais da Microsoft: **MSAL** (conexão da conta) e **Microsoft Graph** (os serviços). Uma conexão por pessoa libera, ao mesmo tempo, todos os serviços que a empresa ligar.

## O que fica disponível

| Serviço | O que a EAR faz | Onde |
|---|---|---|
| **OneDrive e SharePoint** | Salva a planilha da tela (`.xlsx`) na nuvem da empresa, pronta para abrir no Excel. Vai para `EAR/<obra>/<tela>/`, no OneDrive de quem salvou ou nos arquivos do canal do Teams. | Botão **Microsoft**, no alto de todas as telas |
| **Outlook · e-mail** | Envia e-mail pela caixa de quem enviou (fica nos itens enviados da pessoa), com a planilha da tela anexada. Acima de 3 MB, a planilha é salva na nuvem e o e-mail segue com o link. | Botão **Microsoft** |
| **Outlook · calendário** | Agenda compromisso com convidados e, se pedido, cria a reunião do Teams. | Botão **Microsoft** |
| **Teams** | Publica aviso no canal escolhido pela empresa, com a planilha da tela nos arquivos do canal. | Botão **Microsoft** |
| **Excel · planilha fixa** | Atualiza sempre o mesmo arquivo da tela (`<tela> <obra>.xlsx`), no mesmo endereço, em vez de criar um novo. As versões anteriores ficam no histórico de versões da Microsoft. Faz parte do serviço OneDrive. | Botão **Microsoft** › Atualizar a planilha fixa |
| **Tarefas · To Do e Planner** | Cria tarefa com título, prazo e detalhes: na lista de quem cria (To Do) ou no plano e grupo de tarefas escolhidos pela empresa (Planner), atribuída a quem criou. | Botão **Microsoft** › Criar tarefa |
| **Receber da Microsoft** | Traz para a EAR um anexo de e-mail (caixa de entrada de quem está conectado) ou um arquivo do OneDrive / canal. A cópia vai para os anexos da obra escolhida (`<obra>/microsoft/`), até 25 MB por arquivo. | **Microsoft 365 › Receber** |
| **Servidor: envio automático** | O resumo diário e o link do checklist saem pela caixa da empresa, sem depender de alguém conectado. | Automático (ver “Parte do servidor”) |
| **Servidor: aviso de e-mail novo** | Cada e-mail novo na caixa da empresa vira aviso no sino de quem tem acesso total (remetente, assunto, se tem anexo). | **Microsoft 365 › Servidor e avisos** |
| **Entrar com Microsoft** | Botão na tela de entrada, ao lado do e-mail e senha (opcional; ver abaixo). | Tela de entrada |

A “planilha da tela” é a mesma do botão **Excel**: as tabelas que estão na tela (ou na janela aberta), uma aba por tabela.

Tudo o que sai fica registrado em **Microsoft 365 › Envios** (quem, quando, serviço, tela, obra, destino e arquivo). Tudo o que entra fica em **Microsoft 365 › Receber › Trazidos da Microsoft** (quem, quando, obra, de onde veio e o arquivo). Os dois registros não se alteram nem se apagam.

Tarefas e Receber nascem **desligados**: pedem permissão nova na conta de cada pessoa. Quem tem acesso total liga em Configuração; depois disso cada pessoa autoriza de novo na próxima vez que usar.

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
   | Tarefas (se ligado) | `Tasks.ReadWrite` |
   | Receber (se ligado) | `Mail.Read`, `Files.ReadWrite.All` |

6. **Conceder consentimento do administrador**. Sem isso, cada pessoa aprova as permissões ao conectar; se a empresa bloqueia o consentimento de usuários, este passo é obrigatório.
7. A conexão das pessoas não usa segredo de cliente. O segredo só é criado para a entrada com Microsoft ou para a parte do servidor, as duas opcionais (abaixo).

A tela **Microsoft 365 › Configuração** mostra o endereço de retorno e a lista de permissões já prontos para copiar, conforme os serviços ligados.

O mesmo passo a passo, escrito para a DAS Engenharia e com a identidade da Drap, está em `docs/microsoft-365-cadastro-cliente.pdf` (texto em `docs/microsoft-365-cadastro-cliente.md`; para gerar de novo, `node gerar.cjs microsoft` em `scripts/documentos`).

As permissões acima são **delegadas**: a EAR só faz, em nome de cada pessoa, o que a conta dela já pode fazer na Microsoft. Acesso de aplicativo (sem usuário) só existe se a empresa ligar a parte do servidor, e só à caixa da empresa.

## Parte do servidor (opcional)

É o que roda sem ninguém conectado. Aqui o aplicativo se identifica com o próprio **segredo** (credenciais do cliente) e usa **permissões de aplicativo**. Enquanto não for ligada, nada muda: os e-mails automáticos seguem pelo serviço de envio já configurado (ou pelo programa de e-mail da pessoa).

1. Em **Microsoft 365 › Configuração**, informar a **caixa da empresa** (de preferência uma caixa compartilhada criada para a EAR) e gravar.
2. No mesmo aplicativo: **Permissões de API** › Microsoft Graph › **Permissões de aplicativo**: `Mail.Send` e `Mail.Read`. **Conceder consentimento do administrador**.
3. **Restringir o aplicativo à caixa da empresa.** Permissão de aplicativo de correio vale, por padrão, para todas as caixas do diretório. O administrador do Exchange limita o aplicativo a uma caixa (RBAC para aplicativos, ou política de acesso de aplicativo). Não ligar o servidor sem este passo.
4. **Certificados e segredos** › Novo segredo do cliente. Copiar o **Valor** e anotar o vencimento.
5. A Drap grava, nos segredos das funções do Supabase: `MS_CLIENT_SECRET` (o Valor) e `MS_CHAVE` (texto aleatório de 24 caracteres ou mais). No cofre do banco (Vault): `microsoft_chave` (o mesmo texto de `MS_CHAVE`) e `microsoft_funcao_url` (`https://<projeto>.supabase.co/functions/v1/microsoft-avisos`).
6. Publicar as funções `microsoft-avisos` (**sem verificação de JWT**: a Microsoft chama sem credencial do Supabase, como a função `integracao`), `resumo-email` e `chk-email` (as três usam `supabase/functions/_shared/microsoft.ts`).
7. Em **Microsoft 365 › Servidor e avisos**: **Testar o servidor**, **Enviar e-mail de teste para mim** e **Ligar os avisos de e-mail novo**.

Como funciona o aviso: a EAR pede à Microsoft uma assinatura da caixa de entrada da empresa. A cada e-mail novo a Microsoft chama a função, que confere o segredo do aviso (derivado de `MS_CHAVE`), busca remetente e assunto e entrega ao banco. A assinatura vale dois dias e o banco a renova todo dia às 03h40 (`ear-microsoft-renovar`); se vencer, é refeita. A EAR guarda remetente, assunto e data, não o conteúdo do e-mail.

O segredo do aplicativo nunca passa pela tela, pelo banco, por conversa nem pelo repositório.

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

- **Sem segredo no navegador nem no banco.** O segredo da parte do servidor fica só nos segredos das funções. A conexão das pessoas usa o fluxo de código de autorização com PKCE, próprio de aplicativo de página única. O ID do aplicativo e o do diretório são públicos por natureza.
- **A senha da pessoa é digitada na Microsoft.** A EAR não a vê.
- **A credencial fica no navegador de quem conectou**, guardada (cifrada) pelo SDK. Não vai para o banco da EAR.
- **A conexão vale para o usuário da EAR que a fez.** Ao sair da EAR, ou quando outro usuário entra no mesmo navegador, a credencial é apagada.
- **A página `/microsoft.html`** é a página de retorno exigida pelo SDK: só repassa a resposta da Microsoft à janela que pediu a conexão. Ela nunca é servida da cópia para uso sem internet.
- **Configuração** só por quem tem acesso total, com tudo na auditoria. O banco recusa identificador fora do formato.
- Para cortar o acesso de uma pessoa de imediato, o administrador revoga as sessões dela (ou o aplicativo) no portal da Microsoft.

## Como ampliar depois

- **Ligar ou desligar um serviço**: caixa de seleção em Configuração. A lista de permissões pedidas muda junto.
- **Outra permissão do Microsoft Graph** (listas do SharePoint, etc.): campo *Permissões adicionais*, sem mexer no sistema. Ela passa a ser pedida na conexão de cada pessoa.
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
| `src/pages/MicrosoftMais.jsx` | Abas Receber e Servidor e avisos, e o destino das tarefas na Configuração. |
| `supabase/migrations/0158_microsoft_ampliacoes.sql` | Tipos novos de envio, tabelas `microsoft_recebidos`, `microsoft_assinaturas` e `microsoft_avisos`, renovação diária. |
| `supabase/functions/_shared/microsoft.ts` | Credencial do aplicativo, envio pela caixa da empresa e escolha do caminho do e-mail automático. |
| `supabase/functions/microsoft-avisos/index.ts` | Recebe os avisos da Microsoft e atende aos comandos da aba Servidor e avisos. |
| `tests/aceite_microsoft.sql`, `tests/aceite_microsoft_ampliacoes.sql` | Testes de aceite do banco. |

O SDK da Microsoft (cerca de 350 KB) não entra na carga inicial do sistema nem na cópia para uso sem internet.

## O que foi conferido

- Banco: teste de aceite (quem grava, quem lê, registro que não se apaga, primeira entrada com Microsoft).
- Telas: ensaio no navegador com a Microsoft **simulada** (respostas no formato documentado): conexão pela janela, os quatro serviços, registros, mensagens de erro, perfis e celular.
- Segunda parte (tarefas, planilha fixa, receber, servidor): teste de aceite do banco da migração 0158; ensaio das chamadas novas da tela e da função `microsoft-avisos` com a Microsoft **simulada** (confirmação do endereço, segredo do aviso, ligar, renovar, refazer assinatura vencida, desligar). As telas novas não foram ensaiadas no navegador.
- **Não foi possível testar contra a Microsoft de verdade**: depende do cadastro do aplicativo no diretório da empresa. O primeiro uso real deve começar por **Minha conexão › Testar os serviços**, que só consulta a conta e não envia nada.
