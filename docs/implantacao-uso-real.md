# Início do uso real · EAR (DAS Engenharia)

Em 24/12/2026 a plataforma deixou de ser demonstração. Ela está vazia e passa a mostrar só o que as pessoas da
empresa lançarem, cada uma no seu setor, ou a presidência e a diretoria, que têm acesso total.

Endereço: https://erp-das-engenharia.onrender.com

## O que saiu e o que ficou

| Saiu | Ficou |
|---|---|
| A obra fictícia `DEMO-001` com todos os lançamentos | Serviços e centros de custo da empresa |
| Fornecedor, material, equipamento, funções e colaboradores fictícios | Plano de contas, de-para contábil e parâmetros |
| As quatro contas de demonstração (`@demo.ear`) | Rubricas e tabelas de INSS e IRRF, tributos federais, feriados nacionais |
| O histórico de auditoria e os avisos da demonstração | Modelos de checklist de equipamentos e regras da empresa |
| | As contas de pessoas reais e a configuração de backup |

A limpeza está em `supabase/implantacao/limpar_demonstracao.sql`. Ela não é migração de propósito: as migrações
continuam criando a obra fictícia, que os testes automáticos usam. Rodar de novo não muda nada.

Antes de apagar, os dados de demonstração foram copiados para o esquema `arquivo_demo` do próprio banco. Esse
esquema não é usado pela plataforma e nenhum usuário o enxerga. Quando não for mais preciso:
`drop schema arquivo_demo cascade;`.

### Feriados de 2027 e 2028

Em 01/01/2027 entraram os feriados de 2027 e de 2028 que valem para todas as obras, por
`supabase/implantacao/feriados_2027.sql` e `supabase/implantacao/feriados_2028.sql` (também fora das migrações, e
sem efeito se rodarem de novo):

- **Feriados nacionais:** os de data fixa mais a Sexta-feira Santa (26/03/2027 e 14/04/2028). O 1º de janeiro de
  2027 já constava.
- **Carnaval (08 e 09/02/2027; 28 e 29/02/2028) e Corpus Christi (27/05/2027; 15/06/2028):** são ponto
  facultativo, não feriado nacional, e entraram a pedido. Se a empresa trabalhar nesses dias como dia comum, o DP
  exclui a linha.

No ponto, feriado conta como domingo: carga zero e toda hora trabalhada é extra a 100%. A auditoria mostra cada um
como lançado pelo sistema, com o motivo do cadastro.

Ficam para o DP, em **Colaboradores e admissão → Feriados**: os feriados estaduais e municipais da cidade de cada
obra. A Quarta-feira de Cinzas (10/02/2027 e 01/03/2028), de meio expediente, não entrou: o cadastro não tem
feriado de meio dia. O calendário de 2029 precisa ser cadastrado antes da virada de 2028.

## Quem alimenta o quê

Cada pessoa cria a própria conta na tela de entrada ("Criar conta") e fica aguardando. Quem tem acesso total
recebe um aviso no sino e define, em **Usuários e acessos**, o setor, o cargo e as obras da pessoa.

| Setor | Perfil no sistema | O que alimenta |
|---|---|---|
| Presidência e diretoria | Diretor | Tudo, em todas as obras. Cria obras, libera pessoas e define as regras da empresa |
| Engenharia | Engenheiro | Contrato, planejamento, produção, medição e aprovação de compras |
| Controladoria da obra | Controller | Conferência das fichas, produção, custos, fechamento do mês e relatórios |
| Administrativo da obra | ADM da obra | Compras e notas, estoque, caixa da obra, ponto e alimentação |
| Equipamentos | ADM de equipamentos | Checklists, apontamento diário, abastecimentos, requisições e manutenção |
| Financeiro | Financeiro | Contas a pagar e a receber, bancos, impostos e contábil |
| Departamento pessoal | Coordenador de DP | Admissão, ponto, folha, férias, 13º e rescisão |
| Apontador de campo | Apontador | Fichas de campo, com ou sem internet, sem ver valores |

A lista exata de telas de cada setor aparece dentro do sistema, em **Usuários e acessos** e em
**Primeiros passos** (quadro "Quem alimenta cada tela").

O **cargo** é um texto livre que aparece ao lado do nome ("Presidente (CEO)", "Engenheiro residente"). Ele não
libera nada: o que define as telas é o setor.

### Como o presidente (dono da empresa) entra

Pelo **link de criação de conta** (o caminho indicado):

1. Quem já tem acesso total abre **Usuários e acessos**, clica em "Criar link de convite", informa o e-mail do
   presidente, o cargo "Presidente (CEO)" e deixa o setor **Presidência e diretoria · acesso total**.
2. A janela mostra o link uma única vez: copie e envie a ele (e-mail, WhatsApp).
3. Ele abre o link, define a senha, confirma o e-mail e já entra com acesso total, sem esperar liberação.
4. A partir daí ele vê e lança em todas as telas, de todas as obras, cria os acessos das demais pessoas
   (por convite ou liberando contas) e define o nível de cada uma.

Sem o link também funciona: ele cria a conta em "Criar conta" e quem tem acesso total libera em "Liberar acesso".

A plataforma não deixa a empresa ficar sem ninguém com acesso total: o último usuário com esse perfil não pode
ser rebaixado.

### Superadministrador

O **superadministrador** é o nível de quem implanta e responde pela plataforma; pode haver mais de uma conta
nesse nível. Elas têm acesso total, como a presidência e a diretoria, e nenhum outro usuário (nem quem tem acesso
total) consegue rebaixar, bloquear, restringir ou editar essas contas; para os demais, na lista de usuários, elas
aparecem como "conta protegida". Entre si, um superadministrador edita os dados do outro (nome, cargo, vínculo),
mas ninguém tira o acesso total nem põe uma conta desse nível em somente consulta.

Esse nível não é dado pela tela nem por outro usuário. Ele é marcado na implantação, direto no banco:

- **A conta já existe:**
  `update perfis set perfil = 'diretor', super = true, somente_consulta = false, telas_ocultas = '{}' where email = '…'`
- **A pessoa ainda não criou a conta:** a implantação reserva o e-mail com
  `insert into super_reservas (email_hash) values (encode(sha256(convert_to(lower('…'), 'UTF8')), 'hex'))`.
  Fica guardado só o resumo do endereço, por 30 dias. A pessoa cria a conta na tela de entrada ("Primeiro acesso?
  Criar conta") com esse e-mail e, ao confirmar o endereço pelo link que recebe, entra como superadministrador.
  Antes de confirmar, é uma conta comum aguardando liberação. Quem tem acesso total recebe um aviso quando ela
  entra, e os superadministradores veem em "Usuários e acessos" quantas reservas ainda estão abertas.

A reserva só vale pela confirmação de e-mail do serviço de contas: é o clique no link recebido que prova quem é o
dono do endereço. Por isso a conta que nasce já confirmada (criada pelo painel do serviço de contas, ou com a
confirmação de e-mail desligada) não recebe a reserva; nesse caso, marque a conta direto, como no primeiro item.
Oriente a pessoa a confirmar somente a conta que ela mesma criou: se chegar um e-mail de confirmação sem que ela
tenha se cadastrado, ela não deve clicar no link, porque a senha dessa conta foi definida por outra pessoa.

### Painel de controle (ligar e desligar ferramentas)

Uso interno de quem implanta: serve para a negociação do que a empresa contratou. Não entra no guia, nos roteiros
nem em outro documento entregue à empresa.

A tela **Painel de controle** (grupo Sistema) aparece só para superadministradores; para as demais contas, inclusive
a presidência, ela não está no menu nem abre pelo endereço. Nela se liga e desliga, em qualquer quantidade:

- **Telas**: cada item do menu (33 hoje).
- **Abas**: cada aba de uma tela que tem abas (84 hoje), abrindo a lista pela seta "n abas".
- **Recursos gerais**: exportar para Excel, gerar PDF, avisos (sino), leitura por foto, carga por planilha,
  convites e backup no computador. O botão "Microsoft" do alto das telas acompanha a tela "Microsoft 365".

Tudo nasce ligado. Como funciona:

- As mudanças ficam num rascunho ("por aplicar") e só valem depois de **Aplicar alterações**, que mostra o resumo do
  que será ligado e desligado e aceita uma observação (por exemplo, o aditivo que liberou o módulo).
- O que está desligado some para **todas as contas da empresa**: do menu, do endereço direto, das abas, dos botões e
  dos atalhos que levavam até lá (primeiros passos, relatórios, avisos do sino). **Nada é apagado**: ao ligar de
  novo, o que já tinha sido lançado reaparece.
- Quem está com a plataforma aberta recebe a mudança ao trocar de tela ou voltar para a janela (a consulta é feita
  no máximo uma vez por minuto).
- O superadministrador continua vendo tudo, com a marca "desligada" no menu, na aba e no título. O botão
  **Ver como a empresa vê** aplica os desligamentos à sessão dele, para conferir o resultado; "Voltar à visão
  completa" desfaz.
- Tela com todas as abas desligadas conta como desligada. Se um setor ficar sem nenhuma tela ligada, a pessoa vê
  o aviso "Nenhuma ferramenta ativa para o seu setor", com "Verificar de novo" e "Sair".
- "Cadastros" e "Usuários e acessos" levam a marca **tela de base**: podem ser desligadas, mas a confirmação avisa
  o que deixa de poder ser feito pela empresa. O próprio painel não se desliga.
- O **histórico** (quem, quando, o que ligou ou desligou e a observação) fica no fim da tela e só superadministrador
  lê. Ele não aparece na Auditoria da empresa nem vai para o backup que a empresa baixa no computador; a lista do
  que está ligado ou desligado vai, para que a restauração devolva a plataforma como estava.

**Limite a conhecer.** O desligamento vale para as telas (menu, endereço, abas e botões), como já acontece com as
telas ocultas por colaborador. O banco não passa a recusar, por módulo, a leitura ou a gravação de quem tem o setor
liberado; por isso o painel é controle comercial, e não trava de segurança. O que o banco garante é **quem** liga e
desliga: só superadministrador, e com a verificação em duas etapas quando ela é exigida para o acesso total. Para
tirar de alguém o acesso aos dados, continue usando o setor e o nível de acesso do colaborador.

No banco (migração `0159_painel_de_controle`): `controle_ferramentas` guarda só o que foi alterado;
`controle_historico` guarda cada aplicação; `controle_desligadas()` entrega a lista às telas; `controle_definir()`
grava. Teste de aceite: `tests/aceite_painel_controle.sql`. Ao criar tela, aba ou recurso novo, inclua no catálogo
`src/lib/ferramentas.jsx` para que apareça no painel.

### Link de criação de conta (convite)

Em **Usuários e acessos → Convites**, quem tem acesso total cria um link para cada pessoa, já com o setor, o
cargo, as obras, o nível (edição ou somente consulta) e as telas visíveis.

- O link vale para **um e-mail**, **uma única vez**, por **7 dias**. Conta criada com outro e-mail, ou com link
  vencido, usado ou cancelado, nasce aguardando liberação, como qualquer conta sem convite.
- O link aparece só na hora em que é criado. O banco guarda apenas um resumo do código, não o código; se o link
  se perder, crie outro convite para o mesmo e-mail (o anterior deixa de valer).
- A lista mostra cada convite como aguardando, conta criada, cancelado ou vencido, e permite cancelar.
- Quem tem acesso total recebe o aviso "Convite aceito" quando a pessoa cria a conta. Tudo fica na auditoria.

### Nível de acesso de cada colaborador

Em "Definir acesso" (ou no próprio convite), quem tem acesso total escolhe, para cada pessoa:

| O que define | Efeito |
|---|---|
| Setor | Quais telas e dados a pessoa enxerga e alimenta |
| Obras | Em quais obras ela trabalha (presidência, diretoria e financeiro veem todas) |
| Telas visíveis | Telas do setor que saem do menu dessa pessoa |
| Nível | **Consulta e edição** ou **somente consulta** |

Em **somente consulta** a pessoa vê as telas liberadas e não grava nada: o banco recusa lançamento, alteração,
exclusão e envio de arquivo dela, venha da tela ou de chamada direta. A única exceção é marcar os próprios avisos
como lidos. Ocultar uma tela tira a tela do menu e do endereço direto; a proteção dos dados continua sendo a do
setor e das obras.

Para essa pessoa as telas também mudam: os botões de lançar, editar, excluir, aprovar, importar e anexar não
aparecem, e os campos de lançamento ficam travados, com o valor à vista. Isso vale para os campos que gravam
sozinhos (horários do ponto, quantidades da medição, parâmetros e regras) e para os formulários que ficam abertos
na tela ou que abrem ao clicar num registro (lançamento do dia no ponto, diário de obra, ficha do apontador,
checklist, ficha do colaborador). Continuam as abas, os filtros e a escolha de período, abrir e detalhar um
registro, ver anexos e fotos, imprimir e exportar para Excel ou PDF. A aba "Importar arquivo" das integrações,
que só serve para enviar planilha, não aparece para esse nível.

Para quem mantém o sistema: no código das telas, todo botão, ligação ou rótulo que grava leva a marca `data-grava`;
todo campo de lançamento que fica fora de um formulário (`<form>`) leva `data-edita`; os campos de um formulário
que tenha botão de gravar são travados sozinhos. Filtros não levam marca. Um controle novo sem a marca continua
ativo para quem só consulta, e o banco recusa a gravação do mesmo jeito.

Ninguém muda o próprio nível, quem está em somente consulta não gerencia usuários nem convites, e a conta de
superadministrador não pode ser restringida.

## Primeiros passos

Sem nenhuma obra, quem tem acesso total cai na tela **Primeiros passos**, que acompanha a implantação e leva
direto a cada cadastro:

1. Dados da empresa (razão social e CNPJ)
2. Primeira obra
3. Pessoas e setores
4. Fornecedores, materiais e equipamentos (digitados ou importados de planilha)
5. Funções e colaboradores
6. Contrato e planejamento da obra
7. Bancos da empresa
8. Dia a dia: produção, fichas, equipamentos, compras, ponto

O detalhe de cada cadastro e a rotina do primeiro mês estão no [guia de primeiro uso](guia-primeiro-uso.md).

## O que deixou de valer

- Os roteiros de demonstração (`roteiro-demonstracao.md` e `roteiro-demonstracao-cliente.md`) descrevem a obra
  fictícia e as contas de demonstração, que não existem mais na produção. Servem só como registro.
- As contas `@demo.ear` foram apagadas.

## Backup

O backup externo voltou a funcionar em 24/12/2026, num armazenamento novo (`ear-backup-uso-real`). O histórico
está em [backup-e-restauracao.md](backup-e-restauracao.md).

## Conferência

`tests/aceite_uso_real.sql` roda a limpeza numa cópia do banco e confere que: não sobra obra, cadastro fictício
nem conta de demonstração; a estrutura da empresa fica; as travas do banco voltam ligadas; conta nova avisa quem
tem acesso total; o cargo é gravado; cada setor consegue lançar nas suas tabelas e é barrado nas dos outros; e a
presidência lança em todas.
