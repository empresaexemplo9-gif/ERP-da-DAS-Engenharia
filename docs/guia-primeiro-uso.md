# Guia de primeiro uso · EAR

Este guia é para a primeira vez em que a DAS Engenharia usa o EAR com dados reais. Ele diz o que decidir antes, a ordem dos cadastros e a rotina do primeiro mês.

Endereço do sistema: https://erp-das-engenharia.onrender.com

## 1. Três decisões antes de entrar com dado real

O sistema está no ar e funcionando. O banco de dados e o armazenamento das cópias de segurança rodam nos **planos gratuitos** dos serviços, que têm limite de espaço e podem pausar o projeto depois de alguns dias sem uso. Confira no painel de cada serviço as condições atuais.

| Decisão | Por que importa | O que fazer |
|---|---|---|
| **Cópia de segurança** | Todo dia às 03h20 o sistema copia dados, logins e anexos para um armazenamento privado fora do banco e guarda por 30 dias (a cópia do dia 1º de cada mês, por cerca de 13 meses). O diretor também pode manter uma cópia numa pasta do próprio computador. Com dado real, alguém precisa conferir que as cópias estão saindo. | Indicar quem acompanha: em **Usuários e acessos › Cópia de segurança**, conferir toda semana se o último backup aparece como concluído e vincular a pasta do computador do diretor. Dizer se os 30 dias atendem. |
| **Envio de e-mails** | O e-mail de confirmação de conta sai pelo serviço padrão do banco, que tem limite baixo de envios por hora. Com várias pessoas criando conta no mesmo dia, parte dos e-mails pode não sair. O envio automático do checklist ao dono do equipamento também depende de um serviço de e-mail. | Contratar um serviço de envio e configurar o remetente da DAS (endereço e domínio). |
| **Política de senha** | O sistema confere a força da senha na tela. A proteção contra senhas já vazadas na internet está desligada no serviço, e o tamanho mínimo é o padrão. | Ligar a proteção contra senha vazada e definir o tamanho mínimo no painel do serviço. Decidir para quais perfis a verificação em duas etapas será obrigatória (tela **Regras da empresa**). |

## 2. Contas, setores e níveis de acesso

1. Quem tem **acesso total** (presidência e diretoria) cria as obras, libera as pessoas e define as regras da empresa. O sistema não deixa a empresa ficar sem ninguém com esse acesso.
2. O caminho indicado para cada pessoa entrar é o **link de convite**: em **Usuários e acessos → Convites**, quem tem acesso total cria o link já com o setor, o cargo, as obras e o nível. O link vale para um e-mail, uma única vez, por 7 dias, e aparece só na hora em que é criado.
3. Sem convite também funciona: a pessoa cria a conta em "Primeiro acesso? Criar conta", confirma o e-mail pelo link recebido e fica aguardando. Quem tem acesso total recebe o aviso e libera a conta em **Usuários e acessos**.
4. Setores: presidência e diretoria, engenharia, controladoria da obra, administrativo da obra, equipamentos, financeiro, departamento pessoal e apontador de campo. O setor define as telas; o cargo é só um texto que aparece ao lado do nome.
5. Para cada pessoa, quem tem acesso total marca as obras, pode ocultar telas do setor, define o nível (**consulta e edição** ou **somente consulta**, que vê as telas liberadas e não grava nada) e, se quiser, liga o usuário ao cadastro de funcionário.
6. Cada usuário pode ativar a verificação em duas etapas no botão **Segurança**. Para torná-la obrigatória por perfil, o diretor precisa ativá-la primeiro na própria conta.

## 3. Ponto de partida: sistema vazio

A obra fictícia `DEMO-001` e as contas de demonstração, usadas na apresentação, foram removidas em 24/12/2026. O sistema mostra só o que as pessoas da DAS lançarem.

- Ficaram as bases de uso geral: serviços e centros de custo, plano de contas, rubricas e tabelas da folha, tributos, feriados nacionais, modelos de checklist e regras da empresa. As que vêm como exemplo estão indicadas na seção 4 e precisam ser conferidas.
- Sem nenhuma obra, quem tem acesso total cai na tela **Primeiros passos**, que acompanha a implantação e leva direto a cada cadastro.
- Antes de existir obra, as telas já abrem (com as abas e as ferramentas, vazias) e uma faixa no alto traz o botão “Cadastrar a primeira obra”. Os lançamentos só gravam depois que a obra existe; cadastros da empresa, insumos, fornecedores, funções, bancos e usuários gravam desde o início.
- Cada usuário só vê as obras marcadas no seu acesso; presidência, diretoria e financeiro veem todas.

## 4. Cadastros, na ordem

Cada cadastro depende dos anteriores. Vários aceitam carga por planilha (botão de importação na própria tela).

| Ordem | Onde | O que cadastrar | Observação |
|---|---|---|---|
| 1 | Cadastros → Empresa; Empresas e CNPJs | Dados da empresa; filiais, consórcios e SPEs | Só se houver mais de um CNPJ |
| 2 | Cadastros → Centros de custo | Conferir os 48 centros de custo e os grupos | Vêm como exemplo; ajuste a numeração e os grupos da DAS |
| 3 | Cadastros → Serviços, Insumos, Fornecedores, Funções | Listas básicas | Aceitam planilha |
| 4 | Cadastros → Obras | A obra, com cliente, contrato, regime, prazo de recebimento e a empresa que fatura | |
| 5 | Contrato e RPFO | Itens do contrato, preços e a revisão 0 | A revisão vigente é a base de todos os saldos |
| 6 | Cadastros → Índices | Índices de reajuste e data-base | Se o contrato tiver reajuste |
| 7 | Impostos | Municípios, alíquotas e retenções da obra | Com vigência |
| 8 | Colaboradores | Equipes, funções e colaboradores | Carga inicial por planilha (DP ou diretor) |
| 9 | Colaboradores → Configuração do ponto | Período, cargas, limites de hora extra, horário | Vale a partir da data informada |
| 10 | Folha de pagamento → Tabelas e encargos | INSS, IRRF, encargos e rubricas do ano | Vêm como **exemplo**: a folha não fecha até o DP conferir e desmarcar "exemplo" |
| 11 | Equipamentos → Cadastro de frota; Modelos de checklist | Frota própria e alugada, com valor, garantia e modelo de checklist | |
| 12 | Contábil → Plano de contas e de-para | Contas e a conta de cada centro de custo | Vem como exemplo: o contador valida |
| 13 | Financeiro → Bancos e conciliação | Contas bancárias, com saldo inicial e data | |
| 14 | Regras da empresa | O valor de cada regra | Use a lista "Definições pendentes" como roteiro |

## 5. O primeiro mês de uso

1. **Planejamento.** Monte o planejamento do ano (ou do saldo) e aprove. Depois de aprovado ele fica congelado; mudanças são feitas numa nova versão.
2. **Dia a dia da obra.**
   - Produção: lance pela ficha do apontador; o engenheiro confere.
   - Equipamentos: checklist de entrada antes do primeiro apontamento; horas e diesel todo dia.
   - Compras: quem lança envia; o engenheiro e o diretor aprovam; o financeiro programa e paga.
   - Ponto: lançamento diário por equipe; no fim do período, enviar, aprovar e fechar a folha.
3. **Virada do mês.**
   - Medição do cliente: prévia, aprovação e nota fiscal.
   - Medições de locação e de terceiros.
   - Folha: calcular, conferir e fechar.
   - **Fechamento (RD):** vem depois da folha e da medição. O sistema recusa o fechamento sem a justificativa dos desvios e avisa se a folha ou a medição ainda estão em aberto.
4. **Depois de fechado**, só o diretor reabre o mês, com justificativa, e tudo fica na auditoria.

## 6. O que conferir com quem

| Item | Quem confere |
|---|---|
| Tabelas da folha e rubricas | DP da DAS, com uma folha real |
| Plano de contas e de-para | Contador |
| Arquivo de pagamento ao banco | Banco (homologação do arquivo) |
| Guias e eSocial | DP e contador: as guias são estimativas e os arquivos do eSocial são rascunhos |
| Um mês real já fechado | Engenharia e controladoria, para comparar os números do sistema com os da planilha atual |

## 7. Limites que valem no uso real

- O sistema **não transmite** ao eSocial nem ao banco: gera os arquivos para conferência e envio por fora.
- Guias de impostos e da folha são **estimativas** para o fluxo de caixa.
- Não há uso sem internet.
- A regra do banco de horas por dia da semana é uma forma geral; a regra exata do banco de 3,5 horas precisa ser confirmada antes de ser ligada.
- As fotos do checklist na página do dono foram testadas no site publicado com uma imagem de teste; confirme no primeiro checklist real, com as fotos tiradas pelo celular.

## 8. Se algo não funcionar

- **Entra e não vê nada:** o perfil ainda não foi liberado, ou o perfil exige a verificação em duas etapas e a pessoa entrou sem o código.
- **O sistema recusa uma gravação:** a mensagem diz a regra que barrou (mês fechado, falta de aprovação, falta de checklist, regra da empresa). Quase sempre a correção é feita por outro perfil.
- **Um número não bate:** nos relatórios de custo, clique na linha para abrir os lançamentos de origem; na contabilidade, clique no lançamento para abrir o documento.
- **Quem mudou o quê:** tela **Auditoria**, com usuário, data, o antes, o depois e o motivo.
