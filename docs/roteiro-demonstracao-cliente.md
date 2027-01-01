# Roteiro de demonstração · EAR

> **Atenção:** desde 24/12/2026 a plataforma está em uso real. A obra fictícia `DEMO-001` e as contas de demonstração citadas aqui foram removidas; este roteiro fica como registro. Veja [implantacao-uso-real.md](implantacao-uso-real.md).

Este documento apresenta o que será mostrado na demonstração do **EAR**, o sistema de gestão de obras da DAS Engenharia, e o que precisamos definir juntos na reunião.

- **Duração:** cerca de 65 minutos, mais o tempo de perguntas.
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
| 9 | Regras da empresa: o que muda sem programação | 5 min |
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
- A verificação em duas etapas, disponível para cada usuário e, se a empresa quiser, obrigatória por perfil.

### Parte 8 · Pessoal e financeiro

- **Colaboradores e admissão:** checklist de documentos e envio ao departamento pessoal.
- **Ponto diário:** lançamento por equipe, horas extras e horas acima do limite.
- **Folha de pagamento:** calculada dentro do sistema a partir do ponto aprovado.
- **Financeiro:** contas a pagar e a receber geradas a partir das compras, da folha e das medições; fluxo de caixa e posição por banco.
- **Projeção anual:** versões numeradas, saldo do contrato distribuído pelos meses.

### Parte 9 · Regras da empresa

Vários pontos da especificação dependiam de definição da DAS. Eles foram implantados como **regras que a própria empresa escolhe e muda quando quiser**, sem programação. Cada regra começa no padrão; só a diretoria altera, e cada alteração fica registrada com nome e hora.

- Demonstração ao vivo: ligamos, só na obra fictícia, a regra que exige a liberação da frente pela topografia. O sistema passa a recusar a produção sem liberação; registrada a liberação, aceita. Depois devolvemos a regra ao padrão.
- Visão das demais regras, por assunto:

| Assunto | O que a empresa escolhe |
|---|---|
| Acesso e alçadas | Verificação em duas etapas obrigatória por perfil; se a diretoria aprova o nível do engenheiro; se a controladoria vê pessoal (sem salário); quem marca "não se aplica" na admissão; bloqueio do usuário no desligamento |
| Planejamento e produção | Imposto do planejado; liberação de frente pela topografia; alerta de hora extra por unidade produzida |
| Compras e fechamento | Compra vira custo no lançamento ou no envio; nota que chega com o mês fechado; "projetado" pelo planejamento ou pela projeção |
| Pessoal e alimentação | Banco de horas por dia da semana; adicional noturno por equipe; tipos de dia por perfil; refeições por grupo e teto por dia |
| Equipamentos | Desconto por parada mecânica por equipamento (franquia de horas e percentual) |
| Impostos e contabilidade | ISS pelo município, fixo ou pela média de 3 meses; alíquota própria da obra; layout do arquivo do contador; empresas e CNPJs do grupo |

- Ferramentas que acompanham: simulação de reequilíbrio do saldo do contrato, registro das negociações de preço, cronograma dos serviços do planejamento e ficha de cubação por estaca.

## O que o sistema ainda não faz

Para que a avaliação seja feita sobre o que existe de fato:

- **Guias de impostos e da folha** são estimativas para o fluxo de caixa. O valor oficial continua sendo o da DCTFWeb e do FGTS Digital.
- **eSocial:** o sistema gera rascunhos de admissão, remuneração e desligamento para conferência. Não transmite.
- **Arquivo de pagamento ao banco** (remessa e retorno): está pronto, mas precisa ser homologado com o banco antes do uso real.
- **Avisos** são feitos dentro do sistema. O envio automático de e-mail do checklist está pronto, mas só funciona depois de a DAS contratar um serviço de envio.
- **Banco de horas por dia da semana:** foi implantado numa forma geral (as primeiras horas extras do dia vão para o banco); a regra exata do banco de 3,5 horas precisa ser confirmada.
- **Tabelas da folha, rubricas e plano de contas** vêm com valores de exemplo e precisam ser conferidas pelo departamento pessoal e pela contabilidade antes do uso.

## O que precisamos de vocês

Com as regras configuráveis, a maior parte das definições deixou de travar o sistema: na reunião, combinamos **o valor que a DAS quer em cada regra**, usando como lista o documento "Definições pendentes para a DAS Engenharia".

Continuam dependendo de informação da DAS ou de terceiros:

1. **Banco de 3,5 horas:** confirmar se a forma implantada atende ou qual é a regra exata.
2. **Um mês real já fechado** (Projetado I, Projetado II e realizado), para conferir os números do sistema.
3. **Modelos em branco das fichas de campo**, se o impresso precisa seguir o papel atual.
4. **Serviço de e-mail:** se há interesse em contratar, para ligar o envio automático.
5. **Conferências:** tabelas da folha (departamento pessoal), plano de contas (contador) e arquivo de pagamento (banco).

## Depois da reunião

Sairemos com a lista dos módulos aprovados para uso, os ajustes pedidos, o valor escolhido para cada regra, os itens acima com responsável e prazo, e os próximos passos.
