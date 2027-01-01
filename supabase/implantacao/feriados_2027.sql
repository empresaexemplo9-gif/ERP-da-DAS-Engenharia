-- Feriados de 2027 que valem para todas as obras (feriado sem obra = vale para a empresa inteira).
-- Roda uma vez, no banco de produção. Pode rodar de novo sem efeito: só entra a data que ainda não consta sem obra.
--
-- 1. Feriados nacionais: os de data fixa e a Sexta-feira Santa (26/03, dois dias antes da Páscoa de 28/03/2027),
--    que o calendário federal trata como feriado nacional.
-- 2. Carnaval (segunda 08/02 e terça 09/02) e Corpus Christi (quinta 27/05). São ponto facultativo, não feriado
--    nacional: entraram a pedido, em 01/01/2027. Se a empresa trabalhar nesses dias como dia comum, o DP exclui a
--    linha. A Quarta-feira de Cinzas (10/02, meio expediente) não entra: o cadastro não tem feriado de meio dia.
-- Não entram os feriados estaduais e municipais, que dependem da cidade de cada obra. Esses o DP cadastra em
-- Colaboradores e admissão → Feriados.
--
-- No ponto, feriado conta como domingo: carga zero, e toda hora trabalhada é extra a 100%.
--
-- Não é migração de propósito: as migrações criam só o Natal de 2026 e o 1º de janeiro de 2027, que os testes usam.
begin;

-- a auditoria registra cada feriado como lançado pelo sistema, com este motivo
select set_config('app.motivo', 'Feriados nacionais de 2027, cadastrados na implantação', true);

insert into feriados (obra_id, data, nome)
select null, v.data, v.nome
from (values
  (date '2027-01-01', 'Confraternização universal'),
  (date '2027-03-26', 'Paixão de Cristo (Sexta-feira Santa)'),
  (date '2027-04-21', 'Tiradentes'),
  (date '2027-05-01', 'Dia do Trabalho'),
  (date '2027-09-07', 'Independência do Brasil'),
  (date '2027-10-12', 'Nossa Senhora Aparecida'),
  (date '2027-11-02', 'Finados'),
  (date '2027-11-15', 'Proclamação da República'),
  (date '2027-11-20', 'Dia Nacional de Zumbi e da Consciência Negra'),
  (date '2027-12-25', 'Natal')
) as v(data, nome)
where not exists (select 1 from feriados f where f.obra_id is null and f.data = v.data);

select set_config('app.motivo', 'Carnaval e Corpus Christi de 2027 (ponto facultativo), cadastrados como feriado a pedido', true);

insert into feriados (obra_id, data, nome)
select null, v.data, v.nome
from (values
  (date '2027-02-08', 'Carnaval (segunda-feira)'),
  (date '2027-02-09', 'Carnaval (terça-feira)'),
  (date '2027-05-27', 'Corpus Christi')
) as v(data, nome)
where not exists (select 1 from feriados f where f.obra_id is null and f.data = v.data);

commit;
