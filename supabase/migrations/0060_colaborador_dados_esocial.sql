-- EAR · Dados cadastrais do colaborador pedidos pelo eSocial (nascimento, sexo, endereço, CBO da função),
-- para o DP gerar os rascunhos de admissão e desligamento e conferir com o sistema de folha

alter table colaborador_privado add column nascimento date, add column sexo text check (sexo in ('M','F')), add column endereco text, add column cep text, add column municipio_uf text;
alter table funcoes add column cbo text;
