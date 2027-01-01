# Guia de primeiro uso · EAR

Este guia é para a primeira vez em que a DAS Engenharia usa o EAR com dados reais. Ele diz o que decidir antes, a ordem dos cadastros e a rotina do primeiro mês.

Endereço do sistema: https://erp-das-engenharia.onrender.com

## 1. Três decisões antes de entrar com dado real

O sistema está no ar e funcionando. O banco de dados e o armazenamento das cópias de segurança rodam nos **planos gratuitos** dos serviços, que têm limite de espaço e podem pausar o projeto depois de alguns dias sem uso. Confira no painel de cada serviço as condições atuais.

| Decisão | Por que importa | O que fazer |
|---|---|---|
| **Cópia de segurança** | Todo dia às 03h20 o sistema copia dados, logins e anexos para um armazenamento privado fora do banco e guarda por 30 dias (a cópia do dia 1º de cada mês, por cerca de 13 meses). O diretor também pode manter uma cópia numa pasta do próprio computador. Com dado real, alguém precisa conferir que as cópias estão saindo. | Indicar quem acompanha: em **Usuários e acessos › Cópia de segurança**, conferir toda semana se o último backup aparece como concluído e vincular a pasta do computador do diretor. Dizer se os 30 dias atendem. |
| **Envio de e-mails** | O e-mail de confirmação de conta sai pelo serviço padrão do banco, que tem limite baixo de envios por hora. Com várias pessoas criando conta no mesmo dia, parte dos e-mails pode não sair. O envio automático do checklist ao dono do equipamento também depende de um serviço de e-mail. | Contratar um serviço de envio e configurar o remetente da DAS (endereço e domínio). |
| **Senha e verificação em duas etapas** | O sistema exige senha com ao menos 10 caracteres, com letras e números. A proteção contra senhas já vazadas na internet, do serviço de contas, só existe no plano pago e fica desligada. Quem compensa isso é a verificação em duas etapas. | Decidir para quais perfis a verificação em duas etapas será obrigatória (tela **Regras da empresa**), começando por quem tem acesso total e pelo financeiro. |

## 2. Contas, setores e níveis de acesso

1. Quem tem **acesso total** (presidência e diretoria) cria as obras, libera as pessoas e define as regras da empresa. O sistema não deixa a empresa ficar sem ninguém com esse acesso.
2. O caminho indicado para cada pessoa entrar é o **link de convite**: em **Usuários e acessos → Convites**, quem tem acesso total cria o link já com o setor, o cargo, as obras e o nível. O link vale para um e-mail, uma única vez, por 7 dias, e aparece só na hora em que é criado.
3. Sem convite também funciona: a pessoa cria a conta em "Primeiro acesso? Criar conta", confirma o e-mail pelo link recebido e fica aguardando. Quem tem acesso total recebe o aviso e libera a conta em **Usuários e acessos**.
4. Setores: presidência e diretoria, engenharia, controladoria da obra, administrativo da obra, equipamentos, financeiro, departamento pessoal e apontador de campo. O setor define as telas; o cargo é só um texto que aparece ao lado do nome.
5. Para cada pessoa, quem tem acesso total marca as obras, pode ocultar telas do setor, define o nível (**consulta e edição** ou **somente consulta**, que vê as telas liberadas e não grava nada) e, se quiser, liga o usuário ao cadastro de funcionário.
6. Cada usuário pode ativar a verificação em duas etapas no botão **Segurança**. Para torná-la obrigatória por perfil, o diretor precisa ativá-la primeiro na própria conta.

## 3. Ponto de partida: sistema vazio

A obra fictícia `DEMO-001` e as contas de demonstração, usadas na apresentação, foram removidas em 24/12/2026. O sistema mostra só o que as pessoas da DAS lançarem.

- Ficaram as bases de uso geral: serviços e centros de custo, plano de contas, rubricas e tabelas da folha, tributos, feriados nacionais de 2027, modelos de checklist e regras da empresa. As que vêm como exemplo estão indicadas na seção 4 e precisam ser conferidas.
- Sem nenhuma obra, quem tem acesso total cai na tela **Primeiros passos**, que acompanha a implantação e leva direto a cada cadastro.
- Antes de existir obra, as telas já abrem (com as abas e as ferramentas, vazias) e uma faixa no alto traz o botão “Cadastrar a primeira obra”. Os lançamentos só gravam depois que a obra existe; cadastros da empresa, insumos, fornecedores, funções, bancos e usuários gravam desde o início.
- Cada usuário só vê as obras marcadas no seu acesso; presidência, diretoria e financeiro veem todas.

## 4. Cadastros, na ordem

A ordem é a da tela **Primeiros passos**, com os cadastros de apoio no meio. Vários aceitam carga por planilha (botões "Baixar modelo" e "Importar planilha" na própria tela).

| Ordem | Onde | O que cadastrar | Observação |
|---|---|---|---|
| 1 | Cadastros → Empresa; Empresas e CNPJs | Razão social e CNPJ; filiais, consórcios e SPEs | A segunda aba, só se houver mais de um CNPJ |
| 2 | Cadastros → Obras | A obra, com cliente, contrato, regime, prazo de recebimento e a empresa que fatura | Os lançamentos só gravam depois que ela existe |
| 3 | Usuários e acessos | As pessoas, com o setor, as obras e o nível de cada uma | Ver a seção 2 |
| 4 | Cadastros → Centros de custo; Grupos (GCC) | Conferir os 48 centros de custo e os 6 grupos | Vêm como exemplo; ajuste a numeração e os grupos da DAS |
| 5 | Cadastros → Serviços, Insumos, Fornecedores | Listas básicas | Aceitam planilha |
| 6 | Equipamentos e diesel → Cadastro de frota; Modelos de checklist. Materiais e estoque → Depósitos | Frota própria e alugada, com valor, garantia e modelo de checklist; depósitos de material | A frota aceita planilha |
| 7 | Cadastros → Funções. Colaboradores e admissão | Funções com salário de referência, equipes e colaboradores | Carga inicial por planilha (DP ou diretor) |
| 8 | Colaboradores e admissão → Feriados; Configuração do ponto | Feriados da cidade de cada obra; período, cargas, limites de hora extra e horário | Os feriados nacionais de 2027 já estão cadastrados. Faltam os estaduais e municipais de cada obra e, se a empresa parar, Carnaval e Corpus Christi |
| 9 | Folha de pagamento → Rubricas; Tabelas e encargos | INSS, IRRF, encargos e rubricas do ano | Vêm como **exemplo**: a folha não fecha até o DP conferir e desmarcar "exemplo" |
| 10 | Contrato e RPFO | Itens do contrato, preços e a revisão 0 | A revisão vigente é a base de todos os saldos |
| 11 | Cadastros → Índices de reajuste | Índices de reajuste e data-base | Se o contrato tiver reajuste |
| 12 | Impostos | Municípios, alíquotas e retenções da obra | Com vigência |
| 13 | Contábil → Plano de contas e de-para | Contas e a conta de cada centro de custo | Vem como exemplo: o contador valida |
| 14 | Financeiro → Bancos e conciliação | Contas bancárias, com saldo inicial e data | |
| 15 | Regras da empresa | O valor de cada regra | Use a lista "Definições pendentes" como roteiro |
| 16 | Microsoft 365 | Vínculo com OneDrive, Outlook, calendário e Teams | Opcional; ver o documento "Vínculo com a Microsoft 365" |

## 5. O primeiro mês de uso

1. **Planejamento.** Monte o planejamento do ano (ou do saldo) e aprove. Depois de aprovado ele fica congelado; mudanças são feitas numa nova versão.
2. **Dia a dia da obra.**
   - Produção: o apontador lança a ficha de campo, inclusive sem sinal (tela **Campo sem internet**); a controladoria ou a engenharia confere antes de valer.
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
- Sem internet funcionam só as fichas de campo, as requisições de compra e os abastecimentos, pela tela **Campo sem internet**: ficam guardados no aparelho e são enviados quando o sinal volta. O aparelho precisa ter aberto essa tela com internet ao menos uma vez. Limpar os dados do navegador ou desinstalar o aplicativo antes do envio apaga o que não foi enviado; sair da conta não apaga.
- O envio automático de e-mails (checklist ao dono do equipamento e resumo do dia) depende do serviço de e-mail da seção 1. Sem ele, o envio é manual: copiar o link ou abrir o programa de e-mail.
- A leitura de notas, tickets e fichas por foto só funciona depois de a empresa contratar o serviço de IA e cadastrar a chave. Sem a chave, a digitação segue normal.
- O botão **Microsoft** só aparece depois do cadastro que a DAS faz no portal da Microsoft e da configuração na tela **Microsoft 365**.
- A regra do banco de horas por dia da semana é uma forma geral; a regra exata do banco de 3,5 horas precisa ser confirmada antes de ser ligada.
- As fotos do checklist na página do dono foram testadas no site publicado com uma imagem de teste; confirme no primeiro checklist real, com as fotos tiradas pelo celular.

## 8. Se algo não funcionar

- **Entra e não vê nada:** a conta ainda não foi liberada, a pessoa está sem obra liberada, ou o perfil exige a verificação em duas etapas e ela entrou sem o código.
- **Não aparecem os botões de lançar:** a pessoa está em somente consulta. Quem tem acesso total muda o nível em **Usuários e acessos**.
- **Uma tela sumiu do menu:** ela não é do setor da pessoa, ou foi ocultada para ela em **Usuários e acessos**.
- **O sistema recusa uma gravação:** a mensagem diz a regra que barrou (mês fechado, falta de aprovação, falta de checklist, regra da empresa). Quase sempre a correção é feita por outro perfil.
- **Um número não bate:** nos relatórios de custo, clique na linha para abrir os lançamentos de origem; na contabilidade, clique no lançamento para abrir o documento.
- **Quem mudou o quê:** tela **Auditoria**, com usuário, data, o antes, o depois e o motivo.
