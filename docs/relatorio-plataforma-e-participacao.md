# Relatório da plataforma EAR e participação da DAS Engenharia

Posição em 20/12/2026. Plataforma publicada em https://erp-das-engenharia.onrender.com

## 1. Resumo

O EAR foi desenvolvido pela Drap Softwarehouse & Business para a DAS Engenharia, a partir do documento "Especificação funcional e roteiro de demonstração" (12 módulos, 29 anexos). Tudo o que dependia apenas de desenvolvimento está pronto e publicado. O que falta para 100% depende de informações, documentos, contratações e conferências que só a DAS, o contador e o banco podem fornecer.

| Situação frente à especificação | Itens do comparativo |
|---|---|
| Atendido | 81 |
| Atendido como regra configurável (a DAS ajusta na tela "Regras da empresa") | 11 |
| Atendido em parte (falta contratação ou configuração de serviço) | 2 |
| Depende da DAS ou de terceiros | 4 |
| Em aberto por falta de desenvolvimento | 0 |

Hoje o sistema roda apenas com dados fictícios (obra DEMO-001). Os números do roteiro de demonstração foram conferidos no site publicado com três perfis de acesso.

## 2. Funções e ferramentas da plataforma

| Módulo | O que faz |
|---|---|
| Cadastros e acesso | Obras, empresas do grupo (CNPJ), centros de custo, serviços, fornecedores, colaboradores, equipamentos e veículos. Sete perfis de acesso (diretor, engenheiro, controller, ADM, ADM de equipamentos, financeiro, DP), acesso por obra, verificação em duas etapas |
| Planejamento | Orçamento por serviço e por item de custo, cronograma, liberação de frentes, comparação planejado × realizado |
| Produção | Fichas do apontador (viagens, usina, BGS, reciclagem, cubação, topografia), produção diária por serviço e resumo do mês |
| Equipamentos e diesel | Apontamento de horas, paradas e manutenção, custo por equipamento, medição de locação, controle de diesel e cartão combustível, checklist com página pública para o dono do equipamento (com fotos) |
| Compras e estoque | Pedido, aprovação por alçada, lançamento de nota, entrada e saída de estoque, saldo por obra |
| Pessoal | Ponto, horas extras e banco de horas, alimentação e alojamento, folha, holerite, férias, 13º, rescisão, insalubridade e periculosidade, guias estimadas |
| Medições e terceiros | Medição do contrato, reajuste por índice, reequilíbrio, medição de terceiros e carreteiros |
| Fechamento mensal | Conferência de pendências, fechamento com justificativa, reabertura só pelo diretor, resultado da obra (RD) por mês e por ano |
| Projeção anual | Projetado I e II, projeção de recursos, histórico de preços e margem acumulada |
| Financeiro | Contas a pagar e a receber, baixa total e parcial, fluxo de caixa realizado e projetado, bancos, arquivo de pagamento (remessa, com PIX) e leitura do retorno, tudo separável por CNPJ |
| Contábil e impostos | Lançamentos gerados a partir da operação, balancete por CNPJ, cálculo de impostos, exportação para o contador |
| Regras gerais | Auditoria de toda alteração com motivo, exclusão com justificativa, anexos, notificações, bloqueio de mês fechado, cópia de segurança diária automática (com cópia opcional no computador do diretor), tela "Regras da empresa" com 19 regras ajustáveis sem programação |

## 3. O que falta para 100% e de quem depende

Nenhum destes pontos se resolve só com programação. Em cada um, o sistema já tem a estrutura pronta e espera um dado, um documento ou uma contratação.

| Ponto | Situação hoje | O que a DAS precisa fornecer | Consequência se não vier |
|---|---|---|---|
| Homologação bancária | O sistema gera a remessa (inclusive PIX) e lê o retorno em formato padrão, testado só internamente | Banco e agência, número do convênio de pagamentos, manual do layout do banco e um contato do gerente para os testes de homologação | O banco pode recusar o arquivo; os pagamentos continuam digitados no internet banking |
| Serviço de e-mail | Envio automático do checklist ao dono do equipamento publicado, mas desligado | Contratar o serviço de e-mail, definir o endereço remetente e liberar o domínio da empresa | O e-mail segue manual; avisos automáticos não saem |
| Cópia de segurança e regra de senha | Backup diário automático de dados, logins e anexos, guardado por 30 dias em armazenamento privado fora do banco, e cópia opcional no computador do diretor. Restauração dos dados ensaiada com o backup real em 20/12/2026. Banco e armazenamento rodam em planos gratuitos, com limite de espaço e possibilidade de pausa após dias sem uso | Confirmar por quantos dias guardar as cópias, indicar quem acompanha o backup e mantém a cópia no computador, e definir a regra de senha | Valem os 30 dias e a regra de senha padrão; sem alguém acompanhando, uma pausa ou o limite de espaço dos planos gratuitos pode passar despercebido |
| eSocial e guias | Arquivos do eSocial são rascunhos e as guias são estimativas | Decidir se o envio oficial sai do EAR ou do sistema do contador; se for do EAR, certificado digital e acesso ao ambiente de testes do governo | A folha serve para gestão, mas a obrigação legal continua fora do sistema |
| Tabelas da folha | Faixas, percentuais e rubricas cadastrados como exemplo | Uma folha real fechada (sem necessidade de nomes) e a convenção coletiva, para o DP conferir | Valores de folha podem divergir dos oficiais |
| Plano de contas | Plano e classificação dos centros de custo cadastrados como exemplo | Plano de contas do contador, o software que ele usa e o layout de importação | Exportação contábil pode não entrar no sistema do contador |
| Fichas dos anexos 21 a 23 | Fichas funcionam, com layout da Drap | Os modelos em branco usados hoje em campo | A impressão não fica igual à ficha que a equipe conhece |
| Projetado I e II | Cálculo pronto, validado só com dados fictícios | Um mês real já fechado pela DAS, com os números de conferência | Não há como garantir que o resultado bate com o controle atual |
| 29 definições de regra | Todas implementadas com um padrão e ajustáveis | Responder o documento "Definições pendentes" (já enviado em PDF e Word) | O sistema opera com o padrão da Drap, que pode não ser o da empresa |
| Aplicativo offline | Não iniciado; a especificação o coloca em fase posterior | Confirmar se entra nesta fase e em quais telas de campo | O campo depende de internet |
| Carga inicial | Só dados de demonstração | Cadastros reais: obras, centros de custo, colaboradores, equipamentos, fornecedores, saldos iniciais | O sistema não entra em uso |

## 4. Por que a participação da DAS é indispensável

- **Só a DAS tem as credenciais.** Convênio bancário, certificado digital e contratos de serviço são emitidos em nome da empresa. Não podemos obtê-los nem substituí-los.
- **Homologação é feita pelo banco, com o cliente.** O banco só testa arquivos de um correntista com convênio ativo, e o processo costuma levar algumas semanas. Quanto antes começar, antes a remessa entra em uso.
- **Números oficiais precisam de quem responde por eles.** Folha, guias e contabilidade têm responsável legal (DP e contador). O sistema calcula, mas só eles podem atestar que o cálculo está certo.
- **As regras são da empresa.** A especificação deixa escolhas em aberto. Implementamos cada uma com um padrão, mas a decisão final é da DAS.
- **Validação exige dado real.** Enquanto houver só dados fictícios, conseguimos provar que o sistema funciona, não que ele reproduz a realidade da DAS.
- **Segurança dos dados.** A cópia de segurança diária já está ativa, mas por quanto tempo guardar as cópias, quem as acompanha e qual a regra de senha são decisões da empresa.

## 5. O que pedimos à DAS, em ordem

1. Indicar um responsável pelo projeto e um contato em cada área (DP, financeiro, contador, engenharia).
2. Aprovar a contratação do serviço de e-mail e confirmar a retenção das cópias de segurança e a regra de senha.
3. Responder as 29 definições pendentes.
4. Abrir o processo de homologação com o banco e enviar convênio e manual do layout.
5. Enviar plano de contas, layout do contador, uma folha real para conferência e os modelos das fichas.
6. Enviar um mês real fechado para validar o Projetado I e II.
7. Enviar os cadastros reais para a carga inicial.
8. Decidir sobre eSocial e aplicativo offline.

Os itens 1 a 3 liberam o uso com dados reais. Os itens 4 a 8 completam as integrações e as validações.

## 6. Documentos de apoio

- Comparativo item a item com a especificação
- Definições pendentes para a DAS responder (PDF e Word)
- Roteiro de demonstração e guia de primeiro uso
