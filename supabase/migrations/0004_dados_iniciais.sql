-- ERP DAS Engenharia · carga inicial: serviços, grupos e 48 centros de custo (seções 3.3 e 3.4)
insert into servicos (codigo, nome, ordem) values
 ('C.INDIRETO','Custo indireto da obra',1),('SER.TERRA','Terraplenagem',2),
 ('SER.PAV','Pavimentação (sub-base, base, imprimação)',3),('SER.CBUQ','CBUQ (usinagem, transporte e aplicação)',4),
 ('SER.MICRO','Microrrevestimento',5),('SER.TSS','TSD / TSS',6),('SER.RECIC','Reciclagem',7),
 ('SER.DREN','Drenagem profunda',8),('SER.DRENSU','Drenagem superficial',9),('SER.GAP','Galeria de águas pluviais',10),
 ('SER.ARTCOR','Obras de arte corrente',11),('SER.ARTESP','Obras de arte especial',12),
 ('SER.SINALI','Sinalização vertical e horizontal',13),('SER.CONSER','Conservação rodoviária',14),
 ('SER.COMPL','Obras complementares',15),('SER.PROJ','Projeto',16);

insert into gcc (nome, ordem) values ('Pessoal',1),('Serviços',2),('Infraestrutura',3),('Equipamentos',4),('Materiais',5),('Combustíveis',6);

-- O vínculo CC → GCC abaixo é uma SUGESTÃO inicial; a definição é do diretor (ponto em aberto, seção 16.2).
insert into centros_custo (ordem, codigo, nome, tipo, gcc)
select o, 'CC' || lpad(o::text, 4, '0'), n, case when o <= 30 then 'indireto' else 'direto' end, g
from (values
 (1,'Mão de obra indireta','Pessoal'),(2,'Leis sociais indireta','Pessoal'),(3,'Alimentação refeição','Pessoal'),
 (4,'Alimentação café da manhã','Pessoal'),(5,'Combustível e lubrificantes (veículos de apoio)','Combustíveis'),
 (6,'Topografia','Serviços'),(7,'Serviços de terceiros (indireto)','Serviços'),(8,'Laboratório','Serviços'),
 (9,'Material de escritório','Materiais'),(10,'Materiais e ferramentas da obra','Materiais'),
 (11,'Telefone e internet','Infraestrutura'),(12,'Água e energia elétrica','Infraestrutura'),
 (13,'Serviços preliminares (canteiro)','Infraestrutura'),(14,'Mobilização / desmobilização (indireto)','Infraestrutura'),
 (15,'Mobilização interna','Infraestrutura'),(16,'Aluguéis (alojamentos e escritório)','Infraestrutura'),
 (17,'Reservada 17',null),(18,'Reservada 18',null),(19,'Reservada 19',null),(20,'Reservada 20',null),
 (21,'Material de limpeza e higiene','Materiais'),(22,'Despesas administrativas (caixa da obra)','Serviços'),
 (23,'Despesas de viagem / vale-transporte','Pessoal'),(24,'CIPA / segurança do trabalho','Pessoal'),
 (25,'Sinalização de segurança','Infraestrutura'),(26,'Locação de veículos e comboio','Equipamentos'),
 (27,'Custos financeiros','Serviços'),(28,'Taxa de administração central','Serviços'),
 (29,'Licenças e seguros','Serviços'),(30,'Custo de emissão de nota fiscal (todos os impostos)','Serviços'),
 (31,'Mão de obra direta','Pessoal'),(32,'Leis sociais direta','Pessoal'),
 (33,'Locação de máquinas e equipamentos','Equipamentos'),(34,'Serviços de terceiros (direto)','Serviços'),
 (35,'Diesel','Combustíveis'),(36,'Instalação e manutenção de canteiro','Infraestrutura'),
 (37,'Lubrificantes','Combustíveis'),(38,'Fretes e carretos','Serviços'),
 (39,'Aquisição de argila / cascalho','Materiais'),(40,'Aquisição de material betuminoso','Materiais'),
 (41,'Aquisição de massa comercial','Materiais'),(42,'Aquisição de cimento','Materiais'),
 (43,'Aquisição de areia','Materiais'),(44,'Aquisição de brita','Materiais'),
 (45,'Aquisição de materiais diversos','Materiais'),(46,'Mobilização e desmobilização (direto)','Infraestrutura'),
 (47,'Serviços de subempreitada','Serviços'),(48,'Subempreiteiros (saldo de medição)','Serviços')
) v(o, n, g);
