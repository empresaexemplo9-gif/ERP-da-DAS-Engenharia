# EAR · Cópia de segurança e restauração

O EAR faz a própria cópia de segurança, sem depender do plano pago do Supabase.

## O que é copiado, quando e para onde

| | |
|---|---|
| **Dados** | Todas as tabelas do sistema, os usuários (login) e o índice dos arquivos. Cada tabela vira um ou mais arquivos de texto, com uma linha em JSON por registro. |
| **Arquivos** | Tudo o que foi anexado (fotos de checklist, notas, comprovantes, documentos de admissão). Cada arquivo é copiado uma vez e de novo só se mudar. |
| **Quando** | Todo dia às 03h20 (horário de Brasília). O diretor também pode pedir na hora em **Usuários e acessos › Cópia de segurança › Fazer backup agora**. |
| **Para onde** | Armazenamento privado na Vercel (Blob `ear-backup-uso-real`, região São Paulo), fora do Supabase. Nada ali é público. |
| **Por quanto tempo** | Cópias diárias dos últimos 30 dias; a do dia 1º de cada mês fica 400 dias. Os arquivos anexados não são apagados do backup, mesmo que saiam do sistema. |

Organização no armazenamento:

```
dados/AAAA-MM-DD/_manifesto.json            índice do dia: tabelas, linhas e tamanho
dados/AAAA-MM-DD/public.compras.0001.ndjson  uma tabela (em pedaços de até 3 MB)
dados/AAAA-MM-DD/auth.users.0001.ndjson      logins
arquivos/<bucket>/<caminho do arquivo>       anexos, com o mesmo caminho do sistema
```

## Como acompanhar

Em **Usuários e acessos**, o bloco **Cópia de segurança** mostra o último backup concluído, as dez últimas execuções (tabelas, linhas, arquivos, tamanho) e quantos anexos aguardam cópia. Se o último backup concluído tiver mais de 36 horas, aparece um aviso. Só o diretor vê esse bloco.

## Backup no computador do diretor

Além da cópia externa, o diretor pode manter uma cópia numa pasta do próprio computador, de um disco externo ou de uma pasta sincronizada.

- **Onde:** Usuários e acessos › Cópia de segurança › **Backup neste computador**.
- **Vincular:** "Vincular uma pasta deste computador" abre a janela do navegador para escolher a pasta. O sistema cria dentro dela a pasta `EAR-backup` e lembra da escolha neste navegador.
- **Copiar:** "Copiar agora" grava os dados de todas as tabelas (`dados/AAAA-MM-DD/`), a lista de usuários e os anexos que ainda não estão na pasta (`arquivos/`). Ficam as cópias dos últimos 30 dias e a do dia 1º de cada mês.
- **Sozinho:** com a opção marcada, ao abrir o sistema nesse computador a cópia roda sozinha quando a última tem mais de 20 horas, desde que o navegador ainda tenha a permissão da pasta. Se ele pedir a permissão de novo, use "Copiar agora".
- **Conferir:** "Conferir a cópia" lê a cópia mais recente da pasta e confirma que cada tabela tem os arquivos e as linhas do índice e que os anexos estão lá.
- **Navegadores:** gravar em pasta funciona no Chrome e no Edge do computador. Nos demais (Firefox, Safari, celular), o botão baixa um arquivo `.zip` só com os dados, sem os anexos.
- **Logins:** a cópia no computador leva só o identificador e o e-mail de cada usuário, sem as senhas. Restaurando a partir dela, cada pessoa redefine a senha. O backup externo guarda os logins completos.
- **Registro:** cada cópia aparece no histórico como "No computador", com o nome de quem fez.
- **Restaurar:** a pasta `dados/AAAA-MM-DD/` tem o mesmo formato do backup externo e serve ao roteiro `scripts/restaurar-backup.sh` (use só o esquema `public`). O sistema não restaura por dentro da tela: sobrescrever o banco em uso pela tela seria arriscado demais.
- **Cuidado:** a pasta contém dados pessoais e financeiros. Mantenha-a em computador com senha e, de preferência, disco criptografado.

## Peças

| Peça | Onde | Papel |
|---|---|---|
| Rotinas SQL | `supabase/migrations/0116_backup_externo.sql` e `0117_backup_no_computador.sql` | Lista das tabelas, leitura em trechos, fila de arquivos, agendamento diário (pg_cron) e chamada da função (pg_net). |
| Função `backup` | `supabase/functions/backup/` | Lê os dados e os arquivos e envia ao armazenamento. Se passar de 100 segundos, chama a si mesma e continua de onde parou. |
| Função `backup-autoteste` | `supabase/functions/backup-autoteste/` | Diagnóstico: envia um arquivo de 5 MB, confere e apaga. |
| Porta do armazenamento | `backup-vercel/` (projeto `ear-backup` na Vercel) | Recebe as cópias e grava no Blob privado. Só atende com a chave. |
| Chaves | Cofre do banco (vault): `backup_key`, `backup_bypass`, `backup_url`, `backup_funcao_url`. Na Vercel: `BACKUP_KEY` e `BLOB_READ_WRITE_TOKEN`. | Nenhuma chave fica no repositório. |

## Restaurar

A restauração é manual e deve ser feita por quem administra o sistema.

1. **Estrutura.** Crie um projeto Supabase novo (ou outro PostgreSQL) e aplique as migrações de `supabase/migrations/` na ordem. Não cadastre nada.
2. **Baixar o backup.** Com a chave `BLOB_READ_WRITE_TOKEN` (Vercel › projeto `ear-backup` › Settings › Environment Variables):
   ```bash
   npm install @vercel/blob
   ```
   ```bash
   BLOB_READ_WRITE_TOKEN=... node scripts/baixar-backup.mjs 2026-12-20 --arquivos
   ```
   Também dá para baixar arquivo por arquivo no painel da Vercel (Storage › `ear-backup-uso-real`).
3. **Dados.** Com a conexão direta do banco (usuário `postgres`):
   ```bash
   DATABASE_URL=postgres://... scripts/restaurar-backup.sh backup-2026-12-20 public,auth
   ```
   O roteiro carrega tabela por tabela numa única transação, com gatilhos desligados, e recusa tabela que não esteja vazia. Com `public,auth` voltam também os logins, com as mesmas senhas.
4. **Arquivos.** Envie a pasta `backup-.../arquivos/<bucket>/` para o bucket de mesmo nome no projeto novo, mantendo os caminhos (painel do Supabase ou `supabase storage cp -r`).
5. **Conferir.** Compare a contagem de linhas de algumas tabelas com o `_manifesto.json` do dia e abra um anexo pelo sistema.

## O que foi testado e o que não foi

- **Testado em produção:** backup completo (122 tabelas, 810 linhas, 1 anexo) em 39 segundos; leitura de volta de uma tabela idêntica ao banco; envio direto de arquivo de 5 MB; acesso sem chave recusado.
- **Testado no banco de teste:** restauração de todas as tabelas num banco vazio, com conteúdo idêntico ao original em 120 tabelas; permissões (só o diretor consulta e pede; ninguém lê tabela pelas rotinas do backup).
- **Backup no computador, testado no navegador de teste com uma pasta simulada:** vincular, copiar (119 tabelas e 2 anexos), conferir, segunda cópia sem repetir anexos, e recusa para quem não é diretor. Não foi testado numa pasta real do Windows nem a cópia automática ao abrir o sistema.
- **Ensaio de restauração com o backup real (20/12/2026):** os 56 arquivos do backup de produção do dia foram baixados do armazenamento da Vercel (tamanhos conferidos um a um) e os dados restaurados com `restaurar-backup.sh` num banco vazio com a estrutura das migrações, fora do Supabase. As 118 tabelas do sistema conferem com o backup: 50 com dados idênticas (798 linhas) e 68 vazias. O anexo copiado tem o tamanho registrado e abre como imagem. Com o banco restaurado, as 26 telas e 63 abas abriram sem erro no perfil diretor.
- **Não testado:** a restauração dentro de um projeto Supabase de verdade (logins, registro dos anexos e reenvio dos arquivos), porque a conta está no limite de projetos gratuitos; o roteiro `baixar-backup.mjs` (no ensaio os arquivos foram baixados pela porta de entrada da Vercel); a continuação automática de um backup com mais de 100 segundos (o banco atual é pequeno).

## Armazenamento recriado em 24/12/2026

O projeto `ear-backup` deixou de existir na Vercel em 22/12/2026 e o backup diário falhou por três dias (a tela
do diretor mostrou o erro). Em 24/12/2026, com o início do uso real:

- o projeto `ear-backup` foi criado de novo, com a mesma porta (`backup-vercel/`) e o mesmo endereço;
- as cópias passam a ir para um armazenamento novo e vazio, `ear-backup-uso-real` (privado, São Paulo);
- a chave do backup e a chave de acesso à porta foram trocadas por novas, guardadas só no cofre do banco e na Vercel;
- o primeiro backup depois disso copiou 149 tabelas sem erro.

O armazenamento antigo, `ear-backup-arquivos`, continua na conta da Vercel sem projeto ligado e só tem cópias da
fase de demonstração. Pode ser apagado no painel (Storage). O único anexo que existia antes (um arquivo de teste)
foi copiado para o armazenamento antigo e não está no novo.

## Limites

- O plano gratuito da Vercel tem limite de armazenamento e de tráfego no Blob. Com muitas fotos, acompanhe o uso em Storage › `ear-backup-uso-real`.
- O backup depende de o projeto Supabase estar ativo: projeto gratuito pausado por inatividade não roda o agendamento.
- O backup protege contra perda do banco ou do projeto. Um registro alterado por engano continua valendo a auditoria do sistema; o backup diário permite consultar como ele estava em cada dia.
