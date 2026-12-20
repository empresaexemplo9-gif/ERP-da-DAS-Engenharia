// Baixa um backup do EAR do armazenamento privado da Vercel para uma pasta local.
// Uso:  BLOB_READ_WRITE_TOKEN=... node scripts/baixar-backup.mjs AAAA-MM-DD [--arquivos] [pasta-de-destino]
//   Sem --arquivos: só os dados do dia (dados/AAAA-MM-DD/). Com --arquivos: também todos os anexos (arquivos/).
//   A chave fica na Vercel: projeto "ear-backup" › Settings › Environment Variables › BLOB_READ_WRITE_TOKEN.
//   Antes: npm install @vercel/blob (em qualquer pasta, fora do sistema).
import { list, get } from '@vercel/blob'
import { mkdir, writeFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'

const args = process.argv.slice(2); const dia = args.find((a) => /^\d{4}-\d{2}-\d{2}$/.test(a)); const comArquivos = args.includes('--arquivos')
const destino = args.find((a) => a !== dia && a !== '--arquivos') || `backup-${dia}`
if (!dia || !process.env.BLOB_READ_WRITE_TOKEN) { console.error('Uso: BLOB_READ_WRITE_TOKEN=... node scripts/baixar-backup.mjs AAAA-MM-DD [--arquivos] [pasta]'); process.exit(1) }
async function baixar(prefix, tirar) {
  let cursor, n = 0
  do { const r = await list({ prefix, cursor, limit: 1000 })
    for (const b of r.blobs) { const res = await get(b.pathname, { access: 'private' }); if (!res || res.statusCode !== 200) throw new Error('Não consegui ler ' + b.pathname)
      const alvo = join(destino, b.pathname.slice(tirar.length)); await mkdir(dirname(alvo), { recursive: true })
      await writeFile(alvo, Buffer.from(await new Response(res.stream).arrayBuffer())); n++ }
    cursor = r.hasMore ? r.cursor : undefined } while (cursor)
  return n
}
const nd = await baixar(`dados/${dia}/`, `dados/${dia}/`); console.log(`${nd} arquivo(s) de dados em ${destino}/`)
if (!nd) { console.error('Não há backup de dados nesse dia.'); process.exit(1) }
if (comArquivos) console.log(`${await baixar('arquivos/', '')} anexo(s) em ${destino}/arquivos/`)
