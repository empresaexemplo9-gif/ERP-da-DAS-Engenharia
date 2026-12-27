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

1. Abre o endereço acima e cria a própria conta em "Criar conta".
2. Quem já tem acesso total abre **Usuários e acessos**, clica em "Liberar acesso" na conta dele, escolhe o
   setor **Presidência e diretoria · acesso total** e preenche o cargo "Presidente (CEO)".
3. A partir daí ele vê e lança em todas as telas, de todas as obras, e pode liberar as demais pessoas.

A plataforma não deixa a empresa ficar sem ninguém com acesso total: o último usuário com esse perfil não pode
ser rebaixado.

### Superadministrador

Existe uma única conta de **superadministrador**: a de quem implanta e responde pela plataforma. Ela tem acesso
total, como a presidência e a diretoria, e nenhum outro usuário (nem quem tem acesso total) consegue rebaixar,
bloquear ou editar essa conta; na lista de usuários ela aparece como "conta protegida".

Esse nível não é dado pela tela nem por outro usuário. Ele é marcado na implantação, direto no banco
(`update perfis set perfil = 'diretor', super = true where email = '…'`), e o banco não aceita uma segunda conta.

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
