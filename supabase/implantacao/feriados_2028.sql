-- Feriados de 2028 que valem para todas as obras (feriado sem obra = vale para a empresa inteira).
-- Mesmo critério de feriados_2027.sql. Roda uma vez, no banco de produção. Pode rodar de novo sem efeito: só entra
-- a data que ainda não consta sem obra.
--
-- 1. Feriados nacionais: os de data fixa e a Sexta-feira Santa (14/04, dois dias antes da Páscoa de 16/04/2028).
-- 2. Carnaval (segunda 28/02 e terça 29/02; 2028 é bissexto) e Corpus Christi (quinta 15/06). São ponto
--    facultativo, não feriado nacional: entram como em 2027, a pedido. Se a empresa trabalhar nesses dias como
--    dia comum, o DP exclui a linha. A Quarta-feira de Cinzas (01/03, meio expediente) não entra: o cadastro não
--    tem feriado de meio dia.
-- Não entram os feriados estaduais e municipais, que dependem da cidade de cada obra. Esses o DP cadastra em
-- Colaboradores e admissão → Feriados.
--
-- No ponto, feriado conta como domingo: carga zero, e toda hora trabalhada é extra a 100%.
begin;

-- a auditoria registra cada feriado como lançado pelo sistema, com este motivo
select set_config('app.motivo', 'Feriados nacionais de 2028, cadastrados na implantação', true);

insert into feriados (obra_id, data, nome)
select null, v.data, v.nome
from (values
  (date '2028-01-01', 'Confraternização universal'),
  (date '2028-04-14', 'Paixão de Cristo (Sexta-feira Santa)'),
  (date '2028-04-21', 'Tiradentes'),
  (date '2028-05-01', 'Dia do Trabalho'),
  (date '2028-09-07', 'Independência do Brasil'),
  (date '2028-10-12', 'Nossa Senhora Aparecida'),
  (date '2028-11-02', 'Finados'),
  (date '2028-11-15', 'Proclamação da República'),
  (date '2028-11-20', 'Dia Nacional de Zumbi e da Consciência Negra'),
  (date '2028-12-25', 'Natal')
) as v(data, nome)
where not exists (select 1 from feriados f where f.obra_id is null and f.data = v.data);

select set_config('app.motivo', 'Carnaval e Corpus Christi de 2028 (ponto facultativo), cadastrados como feriado a pedido', true);

insert into feriados (obra_id, data, nome)
select null, v.data, v.nome
from (values
  (date '2028-02-28', 'Carnaval (segunda-feira)'),
  (date '2028-02-29', 'Carnaval (terça-feira)'),
  (date '2028-06-15', 'Corpus Christi')
) as v(data, nome)
where not exists (select 1 from feriados f where f.obra_id is null and f.data = v.data);

commit;
