import { sb, q } from './sb'
import { useDados, Erro, dataHora, tentar, confirmar, perguntar } from './util'
import { pedirMotivo, excluirMotivo } from './Crud'

// Anexos de um documento (medição do cliente, planejamento): entram a qualquer momento, mesmo com o documento já aprovado
export function Anexos({ tipo, refId, obraId, titulo, podeAnexar, podeRemover, sugestao = '' }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.from('anexos_doc').select('*').eq('tipo', tipo).eq('ref_id', refId).order('em')), [tipo, refId])
  const subir = async (arq) => { if (!arq) return
    const r = await perguntar('Descrição do anexo', [{ k: 'd', label: 'O que é este arquivo', req: true, def: sugestao }, { k: 'fonte', label: 'Fonte (quem levantou ou de onde veio)' }, { k: 'versao', label: 'Versão ou data do levantamento' }], { msg: arq.name, ok: 'Anexar' }); if (!r) return
    tentar(async () => { const p = `${obraId}/${tipo}/${refId}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
      const { error } = await sb.storage.from('anexos').upload(p, arq); if (error) throw new Error(error.message)
      await q(sb.from('anexos_doc').insert({ obra_id: obraId, tipo, ref_id: refId, descricao: r.d, path: p, fonte: r.fonte || null, versao: r.versao || null })) }, recarregar, 'Arquivo anexado.') }
  const abrir = (a) => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(a.path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  const remover = async (a) => { const m = await pedirMotivo(`O anexo “${a.descricao}” será removido da lista.`, 'Remover anexo', 'Remover'); m && tentar(() => excluirMotivo('anexos_doc', a.id, m), recarregar) }
  return (<section className="bloco"><div className="bloco-topo"><h3>{titulo}</h3>
    {podeAnexar && <label data-grava className="botao sec">Anexar arquivo<input type="file" accept=".pdf,image/*,.xlsx,.xls,.csv,.dwg" hidden onChange={(e) => { subir(e.target.files[0]); e.target.value = '' }} aria-label={'Anexar em ' + titulo} /></label>}</div>
    <Erro msg={erro} />
    <table><thead><tr><th>Arquivo</th><th>Fonte e versão</th><th>Anexado por</th><th>Quando</th><th /></tr></thead>
      <tbody>{(dados || []).map((a) => <tr key={a.id}><td>{a.descricao}</td><td>{[a.fonte, a.versao].filter(Boolean).join(' · ') || '—'}</td><td>{a.por || '—'}</td><td>{dataHora(a.em)}</td>
        <td className="acoes"><button className="link" onClick={() => abrir(a)}>Abrir</button>{podeRemover && <button data-grava className="link perigo" onClick={() => remover(a)}>Remover</button>}</td></tr>)}
        {dados && !dados.length && <tr><td colSpan="5" className="vazio">Nenhum arquivo anexado.</td></tr>}</tbody></table>
  </section>)
}
