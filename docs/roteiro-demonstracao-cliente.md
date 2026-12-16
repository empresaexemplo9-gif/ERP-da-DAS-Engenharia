# Roteiro de demonstração · EAR

Este documento apresenta o que será mostrado na demonstração do **EAR**, o sistema de gestão de obras da DAS Engenharia, e o que precisamos definir juntos na reunião.

- **Duração:** cerca de 60 minutos, mais o tempo de perguntas.
- **Dados:** toda a demonstração usa uma obra fictícia (`DEMO-001`). Nenhum nome, salário ou planilha real aparece.
- **Quem convém participar:** diretoria, engenharia da obra, controladoria, departamento pessoal e financeiro.

## O que a demonstração comprova

A especificação pede que quatro situações sejam demonstradas. Elas são o fio condutor da reunião.

| # | Situação | O que o sistema mostra |
|---|---|---|
| 1 | Contrato de 100 unidades, 80 executadas e 60 medidas | 20 unidades executadas aguardando medição e 20 ainda por executar, em saldos separados que nunca se misturam |
| 2 | Custo acima do planejado | O relatório aponta de onde vem o custo e guarda a justificativa; o mês não fecha sem ela |
| 3 | Correção depois do fechamento | A reabertura é só da diretoria, com justificativa, e fica registrado quem alterou, quando e por quê |
| 4 | Visão de acesso | O usuário de campo não enxerga dados pessoais nem financeiros fora da sua função |

## Agenda

| Parte | Tema | Tempo |
|---|---|---|
| 1 | Visão geral e painel da obra | 5 min |
| 2 | Contrato: executado × medido (situação 1) | 7 min |
| 3 | Planejamento aprovado e congelado | 6 min |
| 4 | Campo: produção, equipamentos, compras e terceiros | 10 min |
| 5 | Fechamento do mês com justificativa de desvio (situação 2) | 10 min |
| 6 | Correção depois do fechamento (situação 3) | 7 min |
| 7 | Perfis e acessos (situação 4) | 5 min |
| 8 | Pessoal e financeiro, em visão geral | 7 min |
| | Encerramento e definições | 3 min |

## O que será mostrado em cada parte

### Parte 1 · Visão geral e painel da obra

- A organização do sistema, que segue o caminho do dinheiro: obra, campo, pessoal, gestão.
- O resultado da obra, planejado × realizado, mês a mês: faturamento, custo, resultado, o que foi faturado e o que já foi recebido.

### Parte 2 · Contrato: executado × medido

- O saldo de cada item do contrato com quatro números lado a lado: contratado, executado, medido e a executar.
- O que já foi executado e ainda não foi medido aparece à parte, com o valor a receber.
- A medição do cliente, com a nota fiscal e os documentos anexados.

### Parte 3 · Planejamento aprovado e congelado

- Depois de aprovado pela diretoria, o planejamento não pode mais ser alterado; mudanças viram uma nova versão.
- Os recursos de cada serviço por tipo: equipamentos, mão de obra, materiais, terceiros.
- O custo unitário comparado com o preço de cada item do contrato, e a comparação entre versões.

### Parte 4 · Campo

Cada informação é apontada uma única vez e segue para o custo, o contrato e o financeiro.

- **Produção diária** por serviço e frente.
- **Equipamentos:** checklist de entrada e saída com fotos e assinaturas, apontamento de horas e diesel, e o custo planejado × realizado por serviço.
- **Compras e notas fiscais:** leitura do XML da nota, aprovação em duas alçadas (engenheiro e diretor) e pagamento pelo financeiro.
- **Contratos de terceiros:** contrato com itens e retenções, medição mensal com aprovação e saldo do contrato.

### Parte 5 · Fechamento do mês

- O realizado comparado com o planejado, já ajustado pela produção do mês.
- Ao tentar fechar o mês com um desvio acima do limite, o sistema recusa e indica qual linha precisa de justificativa.
- O detalhe do desvio mostra a origem: a nota, o fornecedor e quem lançou.
- Com a justificativa registrada, o mês fecha.

### Parte 6 · Correção depois do fechamento

- Com o mês fechado, um lançamento naquele mês é recusado.
- Só a diretoria reabre o mês, informando o motivo.
- A auditoria mostra quem alterou, quando, o que mudou e por quê. A versão fechada original fica preservada.

### Parte 7 · Perfis e acessos

- O mesmo sistema visto por um usuário de campo: ele vê equipamentos, compras e estoque, e não vê pessoal, folha, medição, fechamento nem financeiro.
- A diretoria define o perfil e as obras de cada pessoa. Uma conta nova não acessa nada até ser liberada.
- A verificação em duas etapas, disponível para cada usuário.

### Parte 8 · Pessoal e financeiro

- **Colaboradores e admissão:** checklist de documentos e envio ao departamento pessoal.
- **Ponto diário:** lançamento por equipe, horas extras e horas acima do limite.
- **Folha de pagamento:** calculada dentro do sistema a partir do ponto aprovado.
- **Financeiro:** contas a pagar e a receber geradas a partir das compras, da folha e das medições; fluxo de caixa e posição por banco.
- **Projeção anual:** versões numeradas, saldo do contrato distribuído pelos meses.

## O que o sistema ainda não faz

Para que a avaliação seja feita sobre o que existe de fato:

- **Guias de impostos e da folha** são estimativas para o fluxo de caixa. O valor oficial continua sendo o da DCTFWeb e do FGTS Digital.
- **eSocial:** o sistema gera rascunhos de admissão, remuneração e desligamento para conferência. Não transmite.
- **Arquivo de pagamento ao banco** (remessa e retorno): está pronto, mas precisa ser homologado com o banco antes do uso real.
- **Avisos** são feitos dentro do sistema. O envio automático de e-mail depende de contratar um serviço de envio.
- **Tabelas da folha, rubricas e plano de contas** vêm com valores de exemplo e precisam ser conferidas pelo departamento pessoal e pela contabilidade antes do uso.

## Definições que precisamos de vocês

Estes pontos da especificação dependem de informação da DAS para serem concluídos:

1. **Negociações de preço:** como é o fluxo hoje — quem propõe, quem aprova e o que precisa ficar registrado.
2. **"Média do ISS de 3 meses ou 4%":** em que cálculo essa regra deve ser aplicada.
3. **"Imposto do planejado":** o que deve ser calculado e onde deve aparecer.
4. **Checklist admissional:** se a opção "não se aplica" pode ser marcada só pelo departamento pessoal ou também pela obra.
5. **E-mail automático:** se há interesse em contratar um serviço de envio.

## Depois da reunião

Sairemos com a lista dos módulos aprovados para uso, os ajustes pedidos, as definições acima respondidas ou com responsável e prazo, e os próximos passos.
