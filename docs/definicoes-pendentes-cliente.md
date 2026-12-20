# Definições pendentes para a DAS Engenharia

As definições que o sistema EAR aguardava da DAS foram implantadas como **regras configuráveis**: cada uma já funciona com um valor padrão, e a própria empresa muda quando quiser, sem programação. Este documento lista as 29 definições, o padrão de hoje e as opções, para a DAS dizer **qual valor quer em cada uma**. No fim estão os pontos que continuam dependendo de informação da DAS ou de terceiros.

**Como responder.** Escreva a escolha ao lado do número de cada item. Onde o padrão já atende, basta escrever "manter". As regras são alteradas pelo diretor na tela "Regras da empresa" (menu Sistema) ou no cadastro indicado no item; toda alteração fica registrada com nome e hora.

**Prioridade.** Os itens marcados com (A) mudam cálculo de custo, folha ou imposto e convém responder primeiro. Os marcados com (B) são regras de operação e acesso. Os marcados com (C) são melhorias que a própria especificação trata como desejáveis ou de fase posterior.

**Ainda sem resposta possível pelo sistema.** Os itens 12, 17, 22 e 29 dependem de material ou confirmação da DAS e estão sinalizados com "Pendente".

## 1. Cadastros, perfis e acesso

1. **(A) Centros de custo.** O sistema traz 48 centros de custo de exemplo, editáveis em Cadastros (código, nome e grupo). Precisamos da numeração definitiva e do grupo de cada um, inclusive avarias e desgaste, ou que a DAS ajuste direto no cadastro.
2. **(B) Controller e dados de pessoal.** Padrão: o controller não vê pessoal. Opção: ver o cadastro de colaboradores e o ponto, só para consulta e sem salário. Qual a DAS quer?
3. **(B) Aprovação em dois níveis.** Padrão: o diretor pode aprovar também o nível do engenheiro. Opção: o nível do engenheiro é só do engenheiro. Qual a DAS quer?
4. **(B) Usuário e funcionário.** O usuário pode ser ligado à pessoa do cadastro de pessoal (em Usuários e acessos). Padrão: o desligamento não mexe no acesso. Opção: o desligamento bloqueia o usuário (exceto diretor). Qual a DAS quer?
5. **(B) Verificação em duas etapas.** Padrão: opcional, cada usuário ativa. Opção: obrigatória para os perfis escolhidos; quem entrar sem o código fica sem ver dados. Para quais perfis deve ser obrigatória?
6. **(B) Checklist admissional.** Padrão: ADM da obra, DP e diretor marcam "não se aplica". Opção: escolher os perfis. Quem deve poder marcar?

## 2. Planejamento e produção

7. **(A) Imposto do planejado.** Padrão: o percentual digitado no planejamento. Opção: sempre o percentual do módulo de impostos. Qual a DAS quer?
8. **(B) Negociações de preço.** Registro por obra: item, preço anterior, preço negociado, validade e onde se aplica. O engenheiro aplica o preço a um recurso do planejamento ou da projeção em rascunho. Padrão: sem aprovação. Opção: exigir a aprovação do diretor antes de aplicar. Qual a DAS quer?
9. **(C) Cubação por estaca e cronograma.** Implantados em forma simples: ficha de cubação pelas áreas de seção e cronograma dos serviços do plano pela data de início. Atendem, ou a DAS tem um modelo a seguir?
10. **(B) Liberação de frente pela topografia.** Padrão: sem controle. Opções: só avisar na tela de produção, ou bloquear a produção sem liberação registrada por serviço e frente. Qual a DAS quer, e em quais obras?
11. **(A) Indicador produção × hora extra.** O sistema mostra a hora extra por unidade produzida, por equipe e mês. Padrão: sem alerta. A partir de quantas horas extras por unidade o sistema deve destacar a equipe?
12. **(C) Fichas dos anexos 21 a 23.** Pendente: se o impresso precisa seguir exatamente o papel atual, precisamos dos modelos em branco.

## 3. Equipamentos

13. **(A) Desconto por parada mecânica.** Padrão: o desconto é digitado na medição de locação. Opção, por equipamento: franquia de horas paradas no mês e percentual do valor da hora descontado além da franquia; a medição já sugere o desconto. Quais são a franquia e o percentual de cada contrato de locação?
14. **(B) E-mail ao dono do equipamento.** O envio automático do link do checklist está pronto, mas só funciona com um serviço de e-mail contratado. Padrão: o sistema abre o e-mail pronto para o usuário enviar. A DAS quer contratar o serviço? Qual será o endereço remetente?

## 4. Compras

15. **(A) Custo antes da aprovação.** Padrão: a compra vira custo (pendente) quando é enviada para aprovação. Opção: já no lançamento. Qual a DAS quer?
16. **(A) Nota que chega depois do fechamento.** Padrão: entra no mês de custo em aberto. Opção: só segue depois de o diretor reabrir o mês da nota. Qual a DAS quer?

## 5. Pessoal, ponto e alimentação

17. **(A) Banco de 3,5 horas.** Pendente de confirmação: implantamos uma forma geral, por dia da semana, em que as primeiras horas extras do dia (até o número informado) vão para o banco em vez de serem pagas. Padrão: não usa. É essa a regra do banco de 3,5 h do sábado? Quem tem direito e quando as horas viram pagamento?
18. **(A) Vigilância noturna.** Cada equipe pode ter um percentual próprio de adicional noturno; hora reduzida e prorrogação seguem a regra da obra. Padrão: o percentual da obra. Qual é o percentual da vigilância, e a hora reduzida e a prorrogação valem para ela?
19. **(B) Tipos de dia no ponto.** Padrão: todo perfil que lança ponto usa todos os tipos. Opção: restringir tipos a perfis (por exemplo, abono só pelo DP). Quais tipos devem ser restritos, e a quem?
20. **(A) Alimentação.** Padrão: todos têm direito a todas as refeições, sem teto. Opções: refeições por grupo (campo e escritório) e teto de refeições por colaborador por dia. Quais refeições cada grupo recebe e qual é o teto?

## 6. Fechamento mensal e projeção

21. **(A) "Projetado".** Padrão: o planejamento aprovado. Opção: a última projeção salva do ano. Qual a DAS quer?
22. **(A) Validação de Projetado I e II.** Pendente: precisamos de um mês real já fechado pela DAS (Projetado I, Projetado II e realizado) para conferir se o sistema chega aos mesmos números.
23. **(A) Diferença por quantidade e "indefinido".** O RD mostra o efeito de quantidade (Projetado II − Projetado I) e o restante (realizado − Projetado II: preço, consumo e o que não se explica). Atende, ou a DAS separa de outra forma? Um exemplo calculado resolve.
24. **(B) Simulação de reequilíbrio.** Implantada assim: o saldo a medir de cada item pelo fator de reajuste de uma data escolhida, contra o fator de hoje, pelos índices cadastrados. Atende, ou a regra de reequilíbrio da DAS é outra?

## 7. Impostos e contabilidade

25. **(A) ISS.** Padrão: a alíquota dos municípios da obra. Opções: percentual fixo (4% por padrão) ou a média do ISS retido nos 3 meses anteriores. Qual vale, e em que situação?
26. **(A) Alíquota por tipo de cliente.** Cada obra pode ter uma alíquota total de impostos própria, que vale sobre o módulo. Padrão: não usa. Quais obras ou clientes têm alíquota diferente, e qual é?
27. **(B) Mais de um CNPJ.** Há o cadastro das empresas do grupo (matriz, filial, consórcio, SPE), a empresa que fatura cada obra, e a contabilidade e o financeiro por CNPJ (contas a pagar e a receber, fluxo de caixa e bancos). Quais são as empresas do grupo e qual fatura cada obra?
28. **(B) Exportação para o contador.** O arquivo de lançamentos tem separador, decimal, formato de data e cabeçalho configuráveis. Padrão: ponto e vírgula, vírgula decimal, data dd/mm/aaaa, com cabeçalho. Qual é o software do contador e o layout que ele aceita?

## 8. Infraestrutura

29. **(C) Aplicativo offline.** Pendente: o uso em campo sem internet entra nesta fase ou fica para uma fase posterior, como a especificação indica?

## Conferências que dependem de terceiros

Além das escolhas acima, quatro pontos precisam de conferência por quem responde por eles. Até lá, o sistema os trata como exemplo ou estimativa.

| Item | Quem confere | O que precisamos |
|---|---|---|
| Tabelas da folha e rubricas | DP da DAS | Conferir faixas, percentuais e incidências com uma folha real |
| Plano de contas e de-para dos centros de custo | Contador | Validar as contas e a classificação de cada centro de custo |
| Arquivo de pagamento ao banco (remessa e retorno) | Banco | Homologar o arquivo; precisamos do banco, do convênio e do manual do layout |
| Guias e arquivos do eSocial | DP e contador | As guias são estimativas e os arquivos do eSocial são rascunhos; definir se o envio oficial sai do EAR ou do sistema do contador |

## Decisões de serviço

Dois pontos não são regra de negócio, mas precisam de decisão da DAS:

- **Serviço de envio de e-mail** (checklist ao dono e, no futuro, avisos de aprovação): contratar o serviço e definir o endereço remetente.
- **Cópia de segurança e política de senha:** o backup diário já está ativo: dados, logins e anexos são copiados toda madrugada para um armazenamento privado fora do banco e guardados por 30 dias (a cópia do dia 1º de cada mês, por cerca de 13 meses). O diretor também pode manter uma cópia numa pasta do próprio computador. Precisamos saber se esses prazos atendem, quem na DAS acompanha o backup e a regra de senha (tamanho mínimo, troca periódica).
