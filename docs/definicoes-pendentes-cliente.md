# Definições pendentes para a DAS Engenharia

Este documento reúne o que o sistema EAR ainda precisa que a DAS defina. São 29 perguntas, agrupadas por área, e 4 conferências. O que não dependia de definição já está implantado, salvo dois pontos em teste final; cada resposta abaixo entra numa próxima atualização.

**Como responder.** Pode responder no próprio documento, ao lado do número de cada pergunta. Onde a regra depender de contrato ou convenção coletiva, um exemplo real (uma medição, uma folha, um contrato de locação) ajuda mais que a descrição. Use dados reais apenas no material que nos enviar; o sistema de demonstração continua só com dados fictícios.

**Prioridade.** As perguntas marcadas com (A) mudam cálculo de custo, folha ou imposto e convém responder primeiro. As marcadas com (B) são regras de operação e acesso. As marcadas com (C) são melhorias que a própria especificação trata como desejáveis ou de fase posterior.

## 1. Cadastros, perfis e acesso

1. **(A) Centros de custo.** Qual é a numeração definitiva e o grupo de cada centro de custo, inclusive os de avarias e de desgaste? Hoje o sistema usa uma lista de exemplo com 48 centros de custo.
2. **(B) Controller e dados de pessoal.** O que o controller pode ver de pessoal: só os totais de custo de folha, ou também salário e ponto por colaborador?
3. **(B) Aprovação em dois níveis.** Quando o diretor também atua como engenheiro, ele pode aprovar sozinho os dois níveis (engenheiro e diretor) de uma compra, medição ou planejamento?
4. **(B) Usuário e funcionário.** O usuário do sistema deve ficar ligado ao cadastro de funcionário (mesma pessoa, mesma chapa)? Se sim, o que acontece com o acesso quando o funcionário é desligado?
5. **(B) Verificação em duas etapas.** A verificação em duas etapas deve ser obrigatória? Para todos os perfis ou só para alguns (diretor, financeiro, DP)? Hoje ela é opcional.

## 2. Planejamento

6. **(A) "Imposto do planejado".** Qual percentual de imposto o planejamento deve usar: o do módulo de impostos do mês, um percentual fixo por contrato ou outro?
7. **(B) Negociações de preço.** Como registrar uma negociação de preço com fornecedor ou subempreiteiro: ela muda o preço do planejamento, o da projeção, ou fica só como histórico?
8. **(C) Cubação por estaca e cronograma diário.** A especificação cita os dois como desejáveis. Entram nesta fase? Se sim, precisamos de um exemplo de cada.

## 3. Produção e fichas de campo

9. **(B) Liberação de frente pela topografia.** O que deve ficar bloqueado enquanto a topografia não libera a frente: o lançamento da produção, a ficha do apontador, ou só um aviso? Hoje não há bloqueio.
10. **(A) Indicador produção × hora extra.** Qual é a fórmula do indicador e a partir de que valor ele deve chamar atenção?
11. **(C) Fichas dos anexos 21 a 23.** O layout impresso das fichas precisa seguir exatamente o papel atual? Se sim, precisamos dos modelos em branco.

## 4. Equipamentos

12. **(A) Desconto por parada mecânica.** A especificação diz "conforme o contrato". Qual é a regra: a partir de quantas horas paradas desconta, e quanto? É igual para todos os locadores? Hoje o desconto é digitado na medição de locação, com observação obrigatória.
13. **(B) E-mail ao dono do equipamento.** O checklist deve ser enviado automaticamente por e-mail ao dono? Hoje o sistema gera o link de validação e abre o e-mail pronto para o usuário enviar. O envio automático exige um serviço de e-mail e um endereço remetente da DAS.

## 5. Compras

14. **(A) Custo antes da aprovação.** A compra deve entrar no custo da obra já ao ser lançada, ou só depois de enviada para aprovação?
15. **(A) Nota que chega depois do fechamento.** Quando a nota fiscal chega com o mês já fechado, ela entra no mês seguinte ou o mês é reaberto? Hoje entra no mês de custo em aberto.

## 6. Pessoal, ponto e alimentação

16. **(A) Banco de 3,5 horas.** Como funciona o banco de 3,5 h do sábado: quem tem direito, como as horas são compensadas e quando viram pagamento? A mesma regra muda conforme o dia da semana?
17. **(A) Vigilância noturna.** Qual é a regra do adicional noturno para a vigilância (escala, hora reduzida, prorrogação)?
18. **(B) Tipos de dia no ponto.** A lista de tipos de dia (trabalhado, falta, atestado, folga trabalhada, férias e os demais) está completa? Algum tipo deve ser restrito a um perfil?
19. **(B) Checklist admissional.** Quem pode marcar um documento como "não se aplica": o ADM da obra, o DP ou os dois?
20. **(A) Alimentação.** Quem tem direito a cada refeição e existe teto por colaborador ou por dia?

## 7. Fechamento mensal e projeção

21. **(A) "Projetado".** Na comparação do fechamento, "projetado" é o planejamento aprovado ou a última projeção salva? Hoje o Projetado I é o plano e o Projetado II é o plano ajustado pela produção real do mês.
22. **(A) Validação de Projetado I e II.** Precisamos de um mês real já fechado pela DAS (com os valores de Projetado I, Projetado II e realizado) para conferir se o sistema chega aos mesmos números.
23. **(A) Diferença por quantidade e "indefinido".** Como separar a diferença entre realizado e projetado em efeito de quantidade e efeito "indefinido"? Um exemplo calculado resolve.
24. **(B) Simulação de reequilíbrio.** Qual é a regra da simulação de reequilíbrio do contrato: quais índices, sobre qual saldo e a partir de que data?

## 8. Impostos e contabilidade

25. **(A) ISS.** A regra é a média do ISS dos últimos 3 meses ou 4% fixo? Em que situação vale cada uma?
26. **(A) Alíquota por tipo de cliente.** As alíquotas mudam conforme o cliente (público, privado, consórcio)? Se sim, qual é a tabela?
27. **(B) Mais de um CNPJ.** O sistema precisa atender mais de um CNPJ (filiais, consórcios, SPE)? Hoje trabalha com uma empresa.
28. **(B) Exportação para o contador.** Qual é o software do contador e o layout de importação que ele aceita? Hoje o sistema exporta um arquivo com data, conta débito, conta crédito, valor e histórico.

## 9. Infraestrutura

29. **(C) Aplicativo offline.** O uso em campo sem internet entra nesta fase ou fica para uma fase posterior, como a especificação indica?

## Conferências que dependem de terceiros

Além das definições, quatro pontos precisam de conferência por quem responde por eles. Até lá, o sistema os trata como exemplo ou estimativa.

| Item | Quem confere | O que precisamos |
|---|---|---|
| Tabelas da folha e rubricas | DP da DAS | Conferir faixas, percentuais e incidências com uma folha real |
| Plano de contas e de-para dos centros de custo | Contador | Validar as contas e a classificação de cada centro de custo |
| Arquivo de pagamento ao banco (remessa e retorno) | Banco | Homologar o arquivo; precisamos do banco, do convênio e do manual do layout |
| Guias e arquivos do eSocial | DP e contador | As guias são estimativas e os arquivos do eSocial são rascunhos; definir se o envio oficial sai do EAR ou do sistema do contador |

## Decisões de serviço

Dois pontos não são regra de negócio, mas precisam de decisão da DAS:

- **Envio de e-mail automático** (avisos de aprovação, checklist ao dono): exige contratar um serviço de envio e definir o endereço remetente.
- **Backup e política de senha:** são configurados no serviço de banco de dados. Precisamos saber a retenção de backup desejada e a regra de senha (tamanho mínimo, troca periódica).
