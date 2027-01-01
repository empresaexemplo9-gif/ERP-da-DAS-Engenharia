# Roteiro de demonstração · EAR (DAS Engenharia)

> **Atenção:** desde 24/12/2026 a plataforma está em uso real. A obra fictícia `DEMO-001` e as contas de demonstração citadas aqui foram removidas; este roteiro fica como registro. Veja [implantacao-uso-real.md](implantacao-uso-real.md).

Roteiro para apresentar o sistema ao cliente em cerca de **65 minutos**, usando só a obra fictícia `DEMO-001`.
Endereço: https://erp-das-engenharia.onrender.com

O fio condutor são os quatro cenários que a própria especificação pede para demonstrar:

| # | Cenário da especificação | Onde aparece no roteiro |
|---|---|---|
| 1 | Contrato de 100 unidades, 80 executadas, 60 medidas: os dois saldos não se misturam | Parte 2 |
| 2 | Custo acima do plano: o relatório aponta a origem e guarda a justificativa | Parte 5 |
| 3 | Correção depois do fechamento: só pela alçada certa, com quem, quando e por quê | Parte 6 |
| 4 | Usuário de campo não enxerga dados pessoais nem financeiros fora da sua função | Parte 7 |

---

## Antes da reunião (30 minutos, na véspera)

1. **Contas de acesso.** A primeira conta criada no sistema é o diretor. As três contas de demonstração já existem, ligadas só à obra `DEMO-001`: `engenheiro@demo.ear`, `controller@demo.ear` e `campo@demo.ear` (ADM de equipamentos). As senhas foram entregues em separado; troque-as depois da reunião. Se preferir contas próprias, crie-as e libere o perfil de cada uma em **Usuários e acessos**:
   - engenheiro
   - controller
   - ADM de equipamentos (é o perfil de campo usado no cenário 4)

   Conta criada pela tela precisa confirmar o e-mail pelo link recebido, então use caixas de e-mail a que você tenha acesso. As contas de demonstração não têm caixa de e-mail: não servem para recuperar senha.
2. **Dois navegadores abertos** (ou uma janela normal e uma anônima): um com o diretor, outro para trocar entre os demais perfis. Evita sair e entrar na frente do cliente.
3. **Confira os dados de demonstração.** Entre como diretor, abra o **Painel da obra**, ano 2026, e veja se aparecem: faturamento de R$ 60.000,00 em novembro, e no quadro de saldos do contrato o item 1.1 com 100 / 80 / 60. Se alguém já mexeu nos dados, os números das falas abaixo mudam.
4. **Novembro de 2026 precisa estar aberto** (sem fechamento). A parte 5 fecha o mês ao vivo.
5. **Um arquivo PDF qualquer à mão** (fictício), para os pontos em que o sistema exige anexo.
6. **Regras da empresa no padrão.** Como diretor, abra **Regras da empresa** e confira que nenhuma regra está alterada (as linhas alteradas mostram "Alterada por…"). A Parte 9 liga uma regra ao vivo e a devolve ao padrão.
7. Não use nomes, salários ou planilhas reais em nenhum momento. Tudo o que for digitado ao vivo deve ser fictício.

---

## Parte 1 · Abertura e visão geral (5 min) — perfil: diretor

**Tela: Painel da obra**

- Mostre o menu lateral: os grupos **Obra, Campo, Pessoal, Gestão e Sistema** seguem o caminho do dinheiro, do contrato ao fechamento.
- No quadro **Resultado da obra · planejado × realizado** (ano 2026), aponte novembro:
  - faturamento realizado R$ 60.000,00 contra R$ 60.000,00 planejados;
  - custo realizado R$ 67.000,00 contra R$ 61.000,00 planejados;
  - resultado de −R$ 7.000,00.
- Fala sugerida: "Tudo o que vamos ver daqui em diante explica de onde vem cada um destes números."

---

## Parte 2 · Contrato: executado não é medido (7 min) — cenário 1

**Tela: Painel da obra**, quadro **Saldos do contrato: executado × medido**

- Item 1.1, contrato de 100 unidades:
  - **Executado 80**, **Medido 60**;
  - **Aguardando medição 20** (já feito, o cliente ainda não mediu), valendo R$ 20.000,00;
  - **A executar 20** (ainda falta produzir).
- Fala sugerida: "São dois saldos diferentes e o sistema nunca soma um no outro. O primeiro é dinheiro a receber; o segundo é trabalho a fazer."

**Tela: Contrato e RPFO**

- Mostre o item do contrato, o preço e a revisão vigente (RPFO). O saldo sempre parte da quantidade vigente.

**Tela: Medição do cliente**

- Abra a medição de novembro: quantidade medida, a nota fiscal e o bloco de **anexos** (NF, boletim), que aceita arquivo mesmo com a medição já aprovada.

---

## Parte 3 · Planejamento congelado (6 min) — perfil: diretor

**Tela: Planejamento** (ano 2026)

- O planejamento aprovado está **congelado**: tente editar um recurso e mostre que não há botão de edição.
- Clique no serviço de pavimentação e mostre os recursos em **abas por tipo** (equipamentos, mão de obra, materiais), cada uma com o seu total.
- Mostre o quadro **Custo unitário × preço por item do contrato**: custo direto, custo com indireto, preço e margem por unidade.
- Se sobrar tempo: **Duplicar versão** cria uma nova versão em rascunho, e a comparação detalhada mostra o que mudou em cada serviço e em cada recurso.

---

## Parte 4 · Campo: apontar uma vez (10 min) — perfil: diretor ou engenheiro

Escolha **dois** dos blocos abaixo, conforme o interesse de quem estiver na sala.

**Produção diária**
- Lançamentos de novembro por serviço e frente. É a produção daqui que alimenta o "executado" do contrato e o ajuste do custo planejado.

**Equipamentos e diesel**
- Aba **Checklists**: entrada e saída com fotos obrigatórias, duas assinaturas e link de validação para o dono do equipamento.
- Aba **Medição e consumo do mês** (novembro): o quadro **Equipamentos por serviço** separa o efeito da produção do desvio de custo. Em novembro: planejado R$ 28.800,00, ajustado pela produção R$ 19.200,00, realizado R$ 19.200,00.

**Compras e NF**
- Abra a compra de novembro: itens com serviço e centro de custo, parcelas e anexo.
- Clique em **+ Nova compra** só para mostrar o formulário: importação do XML da NF-e, o campo **Mês de custo** (para nota que chega depois do fechamento) e o campo **Frete de** em cada item.
- Explique a alçada: quem lança envia, o engenheiro aprova, o diretor aprova, o financeiro paga.

**Contratos de terceiros**
- Contrato do subempreiteiro com itens e retenções; medição mensal com documento anexado; aprovação do engenheiro e do diretor; saldo do contrato travando medição acima do contratado.

---

## Parte 5 · Fechamento do mês: desvio com justificativa (10 min) — cenário 2

**Tela: Fechamento mensal (RD)**, mês **novembro de 2026** — perfil: engenheiro

1. Mostre o quadro **Realizado × Projetado I × Projetado II** e explique em uma frase:
   - Projetado I = o plano para um mês cheio;
   - Projetado II = o plano na proporção do que foi produzido;
   - Diferença = realizado − Projetado II.
2. Mostre o quadro **Por grupo de custo**. Em novembro, materiais: Projetado II R$ 24.000,00, realizado R$ 27.200,00, diferença de R$ 3.200,00 (13,3%).
3. Clique em **Fechar o mês**. O sistema **recusa** e diz qual linha está sem justificativa (pavimentação, centro de custo de materiais).
   - Fala sugerida: "Não é a tela que impede: é o banco. Não há como fechar o mês por fora."
4. Clique na linha de materiais. O detalhe mostra **de onde vem o custo**: a nota, o fornecedor, quem lançou.
5. Escreva uma justificativa fictícia (por exemplo, "Compra antecipada para o recesso") e registre.
6. Feche o mês. Agora passa.

**Opcional, 2 min — Tela: Materiais e estoque**, aba **Comprado × aplicado**: a diferença entre o comprado e o aplicado também é justificada, material por material.

---

## Parte 6 · Correção depois do fechamento (7 min) — cenário 3

Continue em **Fechamento mensal (RD)**, novembro já fechado.

1. **Com o controller** (segundo navegador): abra **Compras e NF** e tente lançar uma compra com data de emissão em novembro. O sistema recusa: mês fechado.
   - Mostre a saída prevista: informar um **Mês de custo** em aberto. A nota mantém a data do documento e entra no custo de dezembro.
2. **Com o engenheiro**: mostre que ele não tem como reabrir o mês.
3. **Com o diretor**: clique em **Reabrir**, informe a justificativa. O cabeçalho do RD passa a mostrar quem reabriu e por quê.
4. **Tela: Auditoria**: filtre pela obra e mostre o registro: quem, quando, o que mudou e o motivo.
   - Fala sugerida: "A versão fechada original fica guardada. Se o custo mudar depois, o RD mostra a diferença entre o que foi fechado e o que está valendo."
5. Feche o mês de novo para deixar o ambiente arrumado.

---

## Parte 7 · Cada um vê o que é da sua função (5 min) — cenário 4

**Perfil: ADM de equipamentos** (segundo navegador)

1. Mostre o menu: aparecem **Equipamentos e diesel, Compras e NF, Materiais e estoque**. Não aparecem pessoal, folha, medição, fechamento nem financeiro.
2. Em **Compras e NF**, ele vê só as compras que ele mesmo lançou.
3. Tente abrir pelo endereço uma tela que não é dele (troque o final do endereço para `#folha`). O sistema volta para uma tela permitida.
   - Fala sugerida: "E mesmo que alguém tentasse por fora da tela, o banco não entrega: a regra de acesso está em cada tabela."

**Perfil: diretor**

4. Abra **Usuários e acessos** e mostre que o perfil e as obras de cada pessoa são definidos ali, e que conta nova entra sem acesso nenhum até ser liberada.
5. Mostre o botão **Segurança**, ao lado de "Sair": verificação em duas etapas por aplicativo autenticador, ativada por cada usuário. Adiante que a empresa pode torná-la obrigatória por perfil (Parte 9).

---

## Parte 8 · Pessoal e financeiro, em sobrevoo (7 min) — perfil: diretor

Mostre só as telas; não é preciso lançar nada.

- **Colaboradores e admissão**: checklist de 14 documentos, envio ao DP, e a aba **Previsto × pago**, que compara a mão de obra do plano com a folha sem expor valor individual.
- **Ponto diário**: lançamento do dia por equipe, mapa do mês e a aba **Horas acima do limite**, com reincidência e a opção de pagar ou levar ao banco de horas.
- **Folha de pagamento**: a folha é calculada dentro do sistema a partir do ponto aprovado. Mostre o aviso de **tabelas de exemplo**: enquanto o DP não conferir INSS, IRRF e encargos do ano, a folha não fecha.
- **Financeiro**: contas a pagar e a receber saem sozinhas das compras, da folha, das guias e das medições. Mostre o **Fluxo de caixa** e, em **Bancos e conciliação**, o quadro realizado e projetado por banco.
- **Projeção anual**: versões numeradas que não se apagam; saldo do contrato distribuído pelos meses e custo recalculado pelos recursos do plano.

---

## Parte 9 · Regras da empresa: o que muda sem programação (5 min) — perfil: diretor

Objetivo: mostrar que as definições que a especificação deixou em aberto viraram opções que a própria DAS decide e muda quando quiser.

1. Abra **Regras da empresa** (menu Sistema). Mostre os cinco grupos: acesso e alçadas, planejamento e produção, compras e fechamento, pessoal e alimentação, impostos e contabilidade.
   - Fala sugerida: "Cada regra começa no padrão, que é como o sistema sempre funcionou. Há um valor geral e, onde faz sentido, um valor só desta obra. Só o diretor altera, e a alteração fica na auditoria com nome e hora."
2. **Demonstração ao vivo, só na obra de demonstração.** Na linha **Liberação de frente pela topografia**, coluna "Só em DEMO-001", escolha **Bloqueia a produção sem liberação**.
3. Abra **Produção diária** e tente lançar uma produção (serviço SER.PAV, frente "Frente A", quantidade 10). O sistema recusa: "A topografia ainda não liberou esta frente…".
4. Na mesma tela, em **Frentes liberadas pela topografia**, registre a liberação de SER.PAV na "Frente A" com a data de hoje. Lance a produção de novo: agora é aceita.
5. Ainda em **Produção diária**, exclua a liberação e a produção de teste (o sistema pede o motivo). Só depois volte a **Regras da empresa** e devolva a regra para **seguir a regra geral**: com a regra no padrão, o quadro das liberações deixa de aparecer.
   - Fala sugerida: "Foi a empresa que mudou a regra, na tela, em segundos. Nenhuma linha de programa foi alterada."
6. Passe os olhos, sem alterar, por outras regras que respondem às perguntas da especificação:
   - **Verificação em duas etapas obrigatória** por perfil. Não ative na reunião: quem está no perfil exigido e entrou sem o código fica sem ver dados.
   - **Diretor pode aprovar o nível do engenheiro**; **controller vê pessoal** (sem salário).
   - **Nota que chega com o mês fechado** e **compra vira custo no lançamento ou no envio**.
   - **"Projetado" do RD** pelo planejamento ou pela última projeção.
   - **ISS** pelo município, fixo ou pela média de 3 meses; **layout do arquivo do contador**.
7. Mostre onde ficam as regras que são de cadastro, não desta tela:
   - **Equipamentos → Cadastro de frota**: franquia e percentual do desconto por parada mecânica.
   - **Colaboradores → Configuração do ponto**: banco de horas por dia da semana. **Equipes**: adicional noturno próprio (vigilância).
   - **Contrato e RPFO**: simulação de reequilíbrio do saldo. **Cadastros**: negociações de preço e empresas/CNPJs.

Se sobrar tempo, abra **Planejamento** e mostre o **cronograma dos serviços**.

---

## Encerramento (3 min)

Volte ao **Painel da obra** e feche o raciocínio: o resultado de novembro que abriu a reunião agora tem origem, justificativa e responsável.

### O que dizer com franqueza sobre os limites

- **Guias de imposto e de folha são estimativas** para o fluxo de caixa. O valor oficial é o da DCTFWeb e do FGTS Digital.
- **eSocial**: o sistema gera rascunhos de admissão, remuneração e desligamento para conferência. Não transmite.
- **Arquivo de pagamento ao banco** (remessa e retorno): está pronto, mas precisa de homologação com o banco antes do uso real.
- **Avisos** são pelo sino dentro do sistema. O envio automático de e-mail do checklist já está pronto, mas só funciona depois de a DAS contratar um serviço de envio e informar a chave e o remetente.
- **Regras configuráveis**: o banco de horas por dia da semana é uma forma geral (as primeiras horas extras do dia vão para o banco); a regra exata do banco de 3,5 h precisa ser confirmada. Com mais de um CNPJ, a contabilidade e o financeiro saem por empresa do grupo; o caixa da obra continua por obra.
- **Tabelas da folha, rubricas e plano de contas** vêm como exemplo e precisam ser conferidas pelo DP e pelo contador.

### O que o cliente decide na tela e o que ainda precisamos dele

As definições da especificação viraram regras configuráveis (Parte 9). Na reunião, basta combinar **qual valor a DAS quer em cada regra**; o documento "Definições pendentes para a DAS Engenharia" serve de lista.

O que continua dependendo de informação ou de terceiros:

1. **Banco de 3,5 horas**: confirmar se a forma geral implantada atende ou qual é a regra exata.
2. **Um mês real já fechado** (Projetado I, Projetado II e realizado), para conferir se o sistema chega aos mesmos números.
3. **Modelos em branco das fichas** dos anexos 21 a 23, se o impresso precisa seguir o papel atual.
4. **Serviço de e-mail**: se querem contratar, para ligar o envio automático.
5. **Conferências**: tabelas da folha (DP), plano de contas (contador) e arquivo de pagamento (banco).

---

## Ensaio feito em 18/12/2026

O roteiro foi ensaiado passo a passo num navegador local, com os mesmos dados de demonstração e os quatro perfis (diretor, engenheiro, controller e ADM de equipamentos).

- **Conferiu:** todos os números das Partes 1, 2, 4 e 5; o plano congelado sem botão de edição; a recusa do fechamento sem justificativa e o fechamento depois dela; a reabertura só pelo diretor e o registro na auditoria; o menu do perfil de campo e o retorno ao painel ao abrir `#folha`; as telas da Parte 8; e a Parte 9 inteira (regra ligada, produção recusada, liberação, produção aceita, regra devolvida, exclusão com motivo).
- **No site publicado, em 19/12/2026:** com as três contas de demonstração, entrada, menus, todas as telas e abas, o botão **Segurança** e a saída funcionaram sem erro, e os números do painel conferem. A página pública do dono foi testada com uma foto real.
- **Não coberto pelo ensaio:** a criação de contas pela tela e as ações do diretor no site publicado; o passo 1 da Parte 6 (compra de novembro recusada para o controller) foi só até abrir o formulário, e a recusa está coberta pelos testes do banco; os anexos de arquivo.
- **No site publicado**, vale repetir ao menos as Partes 5, 6 e 9 antes da reunião, porque elas alteram dados: ao final, novembro deve ficar fechado ou aberto conforme o item 4 de "Antes da reunião".

---

## Se algo der errado na hora

- **Tela demora a abrir na primeira vez**: o serviço de hospedagem pode estar "acordando". Abra o sistema alguns minutos antes da reunião.
- **Números diferentes dos deste roteiro**: alguém alterou os dados de demonstração. Siga o roteiro pelos conceitos e leia os valores da tela.
- **O mês não fecha mesmo com a justificativa**: há outra linha com desvio. A mensagem do sistema diz qual; justifique-a também.
- **Ao fechar, o sistema pede uma ressalva**: há ponto lançado sem a folha fechada, ou produção sem medição aprovada no mês. Explique que o fechamento vem depois da folha e da medição, e feche com a ressalva escrita (ela fica gravada).
- **Conta nova não entra**: falta confirmar o e-mail ou falta o diretor liberar o perfil em **Usuários e acessos**.
- **A produção é recusada com aviso de topografia**: a regra da Parte 9 ficou ligada. Volte a **Regras da empresa** e devolva para "seguir a regra geral".
- **Alguém entra e não vê dado nenhum**: a regra de verificação em duas etapas obrigatória foi ligada para o perfil. Desmarque o perfil em **Regras da empresa** ou peça à pessoa para ativar a segunda etapa em **Segurança**.

O estado de cada requisito da especificação, item por item, está em [`comparativo-especificacao.md`](comparativo-especificacao.md).
