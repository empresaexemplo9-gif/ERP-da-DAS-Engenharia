# Plataforma EAR · Vínculo com a Microsoft 365 · Passo a passo para a DAS Engenharia

A plataforma EAR já está pronta para trabalhar junto com a Microsoft 365 da DAS Engenharia. Para o vínculo começar a funcionar falta uma etapa que só a empresa pode fazer: cadastrar a plataforma como aplicativo no portal da Microsoft. Este documento mostra o que fazer, quem faz e como conferir.

## 1. O que o vínculo entrega

| Serviço | O que passa a ser possível |
|---|---|
| OneDrive, SharePoint e Excel | Salvar a planilha de qualquer tela na nuvem da empresa, pronta para abrir no Excel. Os arquivos ficam organizados por obra e por tela. |
| Outlook · e-mail | Enviar a planilha da tela por e-mail, pela caixa de quem enviou. A mensagem fica nos itens enviados da pessoa. |
| Outlook · calendário | Agendar compromissos com convidados a partir de qualquer tela, com reunião do Teams quando desejado. |
| Teams | Publicar avisos no canal escolhido pela empresa, com a planilha da tela nos arquivos do canal. |
| Entrar com Microsoft (opcional) | Entrar na plataforma com a conta da empresa, além do e-mail e senha. |

Tudo é feito pelo botão **Microsoft**, que aparece no alto de todas as telas depois da configuração. Uma única conexão por pessoa libera todos os serviços de uma vez.

## 2. Quem faz o quê

| Quem | O quê | Tempo |
|---|---|---|
| Administrador do Microsoft 365 da DAS | Cadastra o aplicativo no portal da Microsoft (seção 3). | Uma vez, cerca de 15 minutos |
| Presidência ou quem tem acesso total na plataforma | Informa os dois identificadores e escolhe os serviços (seção 4). | Uma vez, cerca de 5 minutos |
| Cada colaborador | Conecta a própria conta Microsoft (seção 5). | Cerca de 1 minuto |
| Drap | Acompanha o primeiro teste e, se a DAS quiser, liga a entrada com a conta Microsoft (seção 6). | Uma reunião curta |

## 3. Cadastro do aplicativo no portal da Microsoft

Feito uma única vez, por um administrador do Microsoft 365 da DAS, em **entra.microsoft.com** (Microsoft Entra). Os nomes dos menus podem variar um pouco conforme o idioma e a versão do portal; os termos em inglês estão entre parênteses.

**Dados para o registro**

| Campo | Valor |
|---|---|
| Nome | `EAR DAS Engenharia` |
| Tipos de conta com suporte | Somente contas deste diretório organizacional, locatário único (Single tenant) |
| URI de redirecionamento · plataforma | Aplicativo de página única, SPA (Single-page application) |
| URI de redirecionamento · endereço | `https://erp-das-engenharia.onrender.com/microsoft.html` |

**Passos**

1. Abra **Registros de aplicativo** (App registrations) e clique em **Novo registro** (New registration).
2. Preencha com os dados da tabela acima. O endereço de redirecionamento precisa ser exatamente o da tabela, e a plataforma precisa ser a de página única (SPA).
3. Clique em **Registrar**. Na **Visão geral** do aplicativo, anote o **ID do aplicativo (cliente)** e o **ID do diretório (locatário)**. Eles são usados na seção 4.
4. Em **Permissões de APIs** (API permissions), clique em **Adicionar uma permissão**, escolha **Microsoft Graph** e depois **Permissões delegadas**. Marque as permissões da tabela abaixo.
5. Ainda em Permissões de APIs, clique em **Conceder consentimento do administrador**. Assim ninguém precisa aprovar as permissões ao conectar. Se a empresa bloqueia o consentimento de usuários, este passo é obrigatório.
6. Não crie segredo de cliente para este vínculo. A conexão de página única não usa segredo.

| Serviço | Permissões delegadas do Microsoft Graph |
|---|---|
| Conta (sempre) | `User.Read` |
| OneDrive, SharePoint e Excel | `Files.ReadWrite.All` |
| Outlook · e-mail | `Mail.Send` |
| Outlook · calendário | `Calendars.ReadWrite` |
| Teams | `Team.ReadBasic.All`, `Channel.ReadBasic.All`, `ChannelMessage.Send`, `Files.ReadWrite.All` |

Se a DAS não for usar algum serviço, as permissões dele podem ficar de fora. A tela de configuração da plataforma mostra a lista exata conforme os serviços ligados, pronta para copiar.

## 4. Configuração na plataforma

Feita por quem tem acesso total, no menu **Sistema**, tela **Microsoft 365**, aba **Configuração**.

1. Cole o **ID do aplicativo (cliente)** e o **ID do diretório (locatário)** anotados na seção 3. Eles não são segredo.
2. Marque os serviços que a empresa vai usar.
3. Confira a **Pasta dos arquivos**. O padrão é `EAR`; dentro dela a plataforma cria uma pasta por obra e por tela.
4. Para o Teams, clique em **Buscar minhas equipes**. A janela da Microsoft abre para quem está configurando conectar a própria conta. Depois escolha a equipe e o canal dos avisos.
5. Em **Onde salvar as planilhas**, escolha entre o OneDrive de quem salvou e os arquivos do canal do Teams, à vista de todos do canal.
6. Em **Situação**, deixe **Ligado** e clique em **Gravar a configuração**.

A partir daí o botão **Microsoft** aparece no alto das telas. Toda alteração da configuração fica registrada na auditoria, e os serviços podem ser ligados ou desligados depois, sem mexer no sistema.

## 5. Conexão de cada pessoa e primeiro teste

1. Na tela **Microsoft 365**, aba **Minha conexão**, clique em **Conectar a conta Microsoft**.
2. A janela da Microsoft abre. Escolha a conta da empresa e conclua a entrada. A senha é digitada na Microsoft; a plataforma não a vê.
3. Clique em **Testar os serviços**. O teste só consulta a conta e não envia nada. O resultado esperado é cada serviço ligado aparecer como **funcionando**.
4. Abra qualquer tela com tabela, clique no botão **Microsoft** e faça o primeiro envio. Sugestão: **Salvar no OneDrive** e abrir o arquivo no Excel.

**Pontos de atenção**

- Se o navegador bloquear a janela da Microsoft, libere as janelas (pop-ups) para o endereço da plataforma e tente de novo.
- Por regra da Microsoft para aplicativos que rodam no navegador, a conexão é renovada a cada 24 horas. Quando isso acontece, a janela da Microsoft abre no próximo uso e, em geral, basta confirmar a conta.
- O apontador e quem tem acesso somente de consulta não têm o botão Microsoft.

## 6. Entrar na plataforma com a conta Microsoft (opcional)

Se a DAS quiser o botão **Entrar com Microsoft** na tela de entrada, são mais quatro passos. Os três primeiros são do administrador, no mesmo aplicativo da seção 3. O último é feito em reunião com a Drap.

1. Em **Autenticação**, clique em **Adicionar uma plataforma**, escolha **Web** e informe o endereço `https://wouuexgifavlkppwtjdv.supabase.co/auth/v1/callback`.
2. Em **Certificados e segredos**, clique em **Novo segredo do cliente**. Copie o campo **Valor**, que aparece uma única vez, e anote a data de vencimento. Ao vencer, a entrada com Microsoft para até o segredo ser trocado.
3. Em **Manifesto**, inclua as declarações opcionais `xms_edov` e `email` no token de identificação (`idToken`) e `xms_edov` no token de acesso (`accessToken`), dentro de `optionalClaims`. Elas permitem à plataforma confirmar que o e-mail informado pela Microsoft foi verificado. Sem elas, a entrada com Microsoft não deve ser ligada.
4. Em reunião com a Drap, o ID do aplicativo, o ID do diretório e o Valor do segredo são informados na hora e digitados direto no painel do serviço de contas da plataforma.

**O segredo nunca deve ser enviado por e-mail, mensagem ou documento.** Ele é passado na reunião e digitado direto no painel.

**Trecho do manifesto para o passo 3**

```json
"optionalClaims": {
  "idToken": [
    { "name": "xms_edov", "source": null, "essential": false, "additionalProperties": [] },
    { "name": "email", "source": null, "essential": false, "additionalProperties": [] }
  ],
  "accessToken": [
    { "name": "xms_edov", "source": null, "essential": false, "additionalProperties": [] }
  ],
  "saml2Token": []
}
```

**Como fica o acesso**

- Quem entra pela primeira vez com a conta Microsoft fica aguardando a liberação do setor e das obras, como qualquer conta nova.
- A entrada com e-mail e senha e a verificação em duas etapas da plataforma continuam valendo.
- O link de convite continua valendo só para a conta criada com e-mail e senha.

## 7. Segurança e privacidade

- **Permissões delegadas.** A plataforma só faz, em nome de cada pessoa, o que a conta dela já pode fazer na Microsoft. Não há acesso geral às caixas de correio nem aos arquivos da empresa.
- **Sem senha e sem segredo na plataforma.** A senha de cada pessoa é digitada na Microsoft. Os dois identificadores da seção 3 são públicos por natureza.
- **Credencial no navegador de quem conectou.** Ela fica guardada de forma cifrada e é apagada ao sair da plataforma ou quando outro usuário entra no mesmo navegador.
- **Registro de tudo o que sai.** Cada envio fica na aba **Envios**, com quem enviou, quando, por qual serviço, de qual tela e para onde. O registro não pode ser alterado nem apagado.
- **Corte de acesso.** Para cortar o acesso de uma pessoa de imediato, o administrador revoga as sessões dela, ou o aplicativo inteiro, no portal da Microsoft.

## 8. O que precisamos de volta

Para concluir o vínculo, a DAS Engenharia informa à Drap:

1. O nome e o contato do administrador do Microsoft 365 que fará o cadastro.
2. Quais serviços serão usados: OneDrive e SharePoint, e-mail, calendário e Teams.
3. A equipe e o canal do Teams que recebem os avisos, se o Teams for usado.
4. Onde as planilhas devem ser salvas: no OneDrive de cada pessoa ou nos arquivos do canal.
5. Se a empresa quer o botão **Entrar com Microsoft** na tela de entrada.
6. A melhor data para o primeiro teste acompanhado pela Drap.

Os dois identificadores do aplicativo não precisam ser enviados à Drap: quem tem acesso total pode colá-los direto na tela de configuração.

O vínculo foi conferido pela Drap em ambiente de teste, com um serviço Microsoft simulado. O primeiro uso com a Microsoft 365 da DAS acontece depois do cadastro da seção 3 e deve começar pelo teste da seção 5, que não envia nada.
