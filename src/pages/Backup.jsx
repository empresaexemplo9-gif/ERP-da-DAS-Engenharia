import { sb, q } from '../lib/sb'
import { useDados, Erro, Selo, dataHora, num, tentar, Carregando } from '../lib/util'

const TAM = (b) => { const n = Number(b) || 0; return n >= 1048576 ? `${num(n / 1048576, 1)} MB` : `${num(n / 1024, 0)} kB` }
const SIT = { ok: ['Concluído', 'ok'], erro: ['Falhou', 'ruim'], rodando: ['Em andamento', 'azul'] }

// Cópia de segurança fora do Supabase: dados de todas as tabelas e arquivos anexados, todo dia às 03h20, num armazenamento privado.
export default function Backup() {
  const { dados, erro, recarregar } = useDados(() => q(sb.rpc('backup_situacao')), [])
  if (erro) return <section className="bloco"><h3>Cópia de segurança</h3><Erro msg={erro} /></section>
  if (!dados) return <section className="bloco"><h3>Cópia de segurança</h3><Carregando /></section>
  const horas = dados.ultimo_ok ? (Date.now() - new Date(dados.ultimo_ok).getTime()) / 3600000 : null
  const andando = dados.ultimas.some((x) => x.status === 'rodando')
  const pedir = () => tentar(() => q(sb.rpc('backup_agora')), () => setTimeout(recarregar, 4000), 'Backup iniciado. Leva de um a alguns minutos; atualize para acompanhar.')
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Cópia de segurança</h3>
        <button className="sec" onClick={recarregar}>Atualizar</button>
        <button onClick={pedir} disabled={andando || !dados.configurado}>Fazer backup agora</button></div>
      <p className="nota">Todo dia às 03h20 o sistema copia os dados de todas as tabelas, os usuários e os arquivos anexados (fotos, notas, documentos) para um armazenamento privado fora do banco de dados. Ficam guardadas as cópias dos últimos 30 dias e a do dia 1º de cada mês por pouco mais de um ano; os arquivos anexados são copiados uma vez e atualizados quando mudam.</p>
      {!dados.configurado && <p className="aviso">O backup externo ainda não está configurado neste ambiente (faltam as chaves no cofre do banco).</p>}
      {dados.configurado && (horas == null ? <p className="aviso">Ainda não há nenhum backup concluído.</p>
        : horas > 36 ? <p className="aviso">Atenção: o último backup concluído foi em {dataHora(dados.ultimo_ok)}, há mais de 36 horas. Peça um backup agora e, se falhar, avise o suporte.</p>
          : <p className="nota"><Selo tom="ok">em dia</Selo> Último backup concluído em {dataHora(dados.ultimo_ok)}.</p>)}
      <p className="nota">Arquivos anexados copiados: {num(dados.arquivos_copiados, 0)} ({TAM(dados.arquivos_bytes)}) · aguardando cópia: {num(dados.arquivos_pendentes, 0)}{Number(dados.arquivos_com_falha) > 0 && <> · <Selo tom="ruim">{dados.arquivos_com_falha} com falha</Selo></>}</p>
      <div className="rolagem"><table>
        <thead><tr><th>Início</th><th>Tipo</th><th>Situação</th><th className="dir">Tabelas</th><th className="dir">Linhas</th><th className="dir">Arquivos novos</th><th className="dir">Tamanho</th><th>Observação</th></tr></thead>
        <tbody>{dados.ultimas.map((x) => <tr key={x.id}><td>{dataHora(x.inicio)}</td><td>{x.tipo === 'manual' ? `Manual${x.pedido_por ? ' · ' + x.pedido_por : ''}` : 'Automático'}</td>
          <td><Selo tom={SIT[x.status][1]}>{SIT[x.status][0]}</Selo></td><td className="dir">{num(x.tabelas, 0)}</td><td className="dir">{num(x.linhas, 0)}</td><td className="dir">{num(x.arquivos, 0)}</td><td className="dir">{TAM(x.bytes)}</td><td>{x.erro || '—'}</td></tr>)}
          {!dados.ultimas.length && <tr><td colSpan="8" className="vazio">Nenhum backup registrado ainda.</td></tr>}</tbody>
      </table></div>
    </section>
  )
}
