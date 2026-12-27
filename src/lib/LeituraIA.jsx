import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { sb } from './sb'
import { Erro, Carregando, confirmar } from './util'
import { useApp } from '../App'

// Leitura de ficha, nota, ticket ou abastecimento por foto. A foto fica de um lado e os campos lidos do outro;
// a pessoa corrige o que for preciso e só então os dados vão para a tela de lançamento, onde ainda é preciso salvar.

const base64 = (blob) => new Promise((res, rej) => { const r = new FileReader(); r.onload = () => res(String(r.result).split(',')[1] || ''); r.onerror = () => rej(new Error('Não foi possível ler o arquivo.')); r.readAsDataURL(blob) })

// foto de celular chega grande: reduz para até 2200 px no lado maior antes de enviar
async function preparar(arq) {
  if (arq.type === 'application/pdf' || /\.pdf$/i.test(arq.name || '')) {
    if (arq.size > 6 * 1024 * 1024) throw new Error('O PDF passa de 6 MB. Use um arquivo menor ou fotografe a página.')
    return { tipo: 'application/pdf', dados: await base64(arq) }
  }
  if (!String(arq.type).startsWith('image/')) throw new Error('Escolha uma foto (JPG, PNG) ou um PDF.')
  let img
  try { img = await createImageBitmap(arq) } catch { throw new Error('Não foi possível abrir a foto. Tire de novo ou escolha outro arquivo.') }
  const f = Math.min(1, 2200 / Math.max(img.width, img.height))
  const c = document.createElement('canvas'); c.width = Math.round(img.width * f); c.height = Math.round(img.height * f)
  c.getContext('2d').drawImage(img, 0, 0, c.width, c.height)
  const blob = await new Promise((res) => c.toBlob(res, 'image/jpeg', 0.88))
  if (!blob) throw new Error('Não foi possível preparar a foto.')
  return { tipo: 'image/jpeg', dados: await base64(blob) }
}

// depois de salvar o lançamento: liga a leitura ao registro, para o painel de divergências comparar foto × lançado
export const aplicarLeitura = (id, aplicado, tabela, refId) => (id ? sb.rpc('leitura_ia_aplicar', { p_id: id, p_aplicado: aplicado || null, p_ref_tabela: tabela || null, p_ref_id: refId || null }).then(() => null, () => null) : Promise.resolve(null))

export function LeituraIA({ tipo, subtipo, titulo, campos = [], linhas = null, arquivo = null, caminho = null, bucket = 'anexos', onUsar, onClose }) {
  const { obra } = useApp()
  const [arq, setArq] = useState(arquivo); const [url, setUrl] = useState(null); const [fase, setFase] = useState(arquivo || caminho ? 'lendo' : 'escolher')
  const [err, setErr] = useState(null); const [res, setRes] = useState(null); const [cab, setCab] = useState({}); const [ls, setLs] = useState([])
  const rodou = useRef(false)

  const ler = async (a) => {
    setErr(null); setFase('lendo')
    try {
      const pronto = await preparar(a)
      const { data, error } = await sb.functions.invoke('ler-foto', { body: { obra_id: obra.id, tipo, subtipo: subtipo || null, campos: campos.map(({ k, l, t, op, d }) => ({ k, l, t, op, d })), linhas: linhas ? linhas.map(({ k, l, t, op, d }) => ({ k, l, t, op, d })) : null, path: caminho, arquivo: pronto } })
      if (error) throw new Error('Não foi possível chamar a leitura automática. Confira a conexão e tente de novo.')
      if (data?.erro === 'nao_configurado') throw new Error('A leitura por foto ainda não foi ativada: falta cadastrar a chave do serviço de IA no painel do banco (segredo ANTHROPIC_API_KEY da função ler-foto). Enquanto isso, digite os dados normalmente.')
      if (data?.erro) throw new Error(data.erro)
      // a dúvida acompanha a linha, mesmo que outra seja removida na conferência
      const dv = data.duvidas || []
      setRes(data); setCab(data.lido?.campos || {}); setLs((data.lido?.linhas || []).map((l, i) => ({ ...l, _duv: dv.filter((d) => d.startsWith(`${i + 1}.`)).map((d) => d.slice(String(i + 1).length + 1)) }))); setFase('conferir')
    } catch (e) { setErr(e.message); setFase('erro') }
  }
  useEffect(() => {
    if (rodou.current) return; rodou.current = true
    if (arquivo) ler(arquivo)
    else if (caminho) sb.storage.from(bucket).download(caminho).then(({ data, error }) => { if (error || !data) { setErr('Não foi possível abrir o arquivo anexado.'); setFase('erro'); return }
      const a = new File([data], caminho.split('/').pop() || 'anexo', { type: data.type || (/\.pdf$/i.test(caminho) ? 'application/pdf' : 'image/jpeg') }); setArq(a); ler(a) })
    /* eslint-disable-next-line */ }, [])
  useEffect(() => { if (!arq) return undefined; const u = URL.createObjectURL(arq); setUrl(u); return () => URL.revokeObjectURL(u) }, [arq])

  const fechar = async () => { if (fase === 'conferir' && !(await confirmar('A leitura feita será descartada.', { titulo: 'Fechar sem usar a leitura?', ok: 'Descartar leitura' }))) return
    if (res?.leitura_id) sb.rpc('leitura_ia_descartar', { p_id: res.leitura_id }).then(() => null, () => null)
    onClose() }
  // Esc fecha só esta janela, não a tela de lançamento que está por baixo
  const fecharRef = useRef(fechar); fecharRef.current = fechar
  useEffect(() => { const f = (e) => { if (e.key === 'Escape') { e.stopPropagation(); fecharRef.current() } }; window.addEventListener('keydown', f, true); return () => window.removeEventListener('keydown', f, true) }, [])

  const duv = new Set(res?.duvidas || [])
  const tipoInput = (c) => (c.t === 'n' ? 'number' : c.t === 'h' ? 'time' : c.t === 'd' ? 'date' : 'text')
  const usar = () => { const validas = ls.map(({ _duv, ...l }) => l).filter((l) => Object.values(l).some((v) => v !== '' && v != null)); onUsar({ campos: cab, linhas: validas }, res.leitura_id, arq) }
  const ehPdf = arq && (arq.type === 'application/pdf' || /\.pdf$/i.test(arq.name || ''))

  // fora da árvore da tela de lançamento: botões e Enter daqui não enviam o formulário que está por baixo
  return createPortal(
    <div className="modal-fundo" style={{ zIndex: 60 }}>
      <div className="modal largo" role="dialog" aria-modal="true" aria-label={titulo || 'Leitura por foto'}>
        <div className="modal-topo"><h3>{titulo || 'Leitura por foto'}</h3><button type="button" className="link" onClick={fechar} aria-label="Fechar leitura">✕</button></div>
        {fase === 'escolher' && <>
          <p className="nota">Escolha a foto ou o PDF do documento. A leitura preenche os campos para você conferir ao lado da imagem; nada é gravado antes de você confirmar e salvar o lançamento.</p>
          <div className="form"><label className="cheio"><span>Foto ou PDF</span><input type="file" accept=".pdf,image/*" aria-label="Foto para leitura" onChange={(e) => { const a = e.target.files[0]; if (a) { setArq(a); ler(a) } }} /></label></div></>}
        {fase === 'lendo' && <Carregando texto="Lendo o documento… costuma levar de 10 a 40 segundos." />}
        {fase === 'erro' && <><Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={onClose}>Fechar</button>{arq && !/ainda não foi ativada/.test(err || '') && <button type="button" onClick={() => ler(arq)}>Tentar de novo</button>}</div></>}
        {fase === 'conferir' && <>
          {(res.avisos || []).length > 0 && <div className="aviso">{res.avisos.map((a, i) => <div key={i}>{a}</div>)}</div>}
          <p className="nota">Confira cada campo com a imagem e corrija o que estiver diferente. {duv.size > 0 ? <>Os <b>{duv.size} campo(s) destacados</b> foram lidos com dúvida ou estavam ilegíveis. </> : ''}Ao usar a leitura, os dados vão para a tela de lançamento; só ficam gravados quando você salvar lá.</p>
          <div className="ia-grade">
            <div className="ia-foto">{url && (ehPdf ? <iframe title="Documento" src={url} /> : <img src={url} alt="Documento fotografado" />)}</div>
            <div className="ia-dados">
              {campos.length > 0 && <div className="form">{campos.map((c) => <label key={c.k} className={duv.has(c.k) ? 'duvida' : ''}><span>{c.l}{duv.has(c.k) ? ' · conferir' : ''}</span>
                {c.op ? <select value={cab[c.k] ?? ''} onChange={(e) => setCab({ ...cab, [c.k]: e.target.value })}><option value="">—</option>{[...new Set([...c.op, cab[c.k]].filter(Boolean))].map((o) => <option key={o}>{o}</option>)}</select>
                  : <input type={tipoInput(c)} step="any" value={cab[c.k] ?? ''} onChange={(e) => setCab({ ...cab, [c.k]: e.target.value })} />}</label>)}</div>}
              {linhas && <><div className="rolagem"><table className="ficha">
                <thead><tr><th>Nº</th>{linhas.map((c) => <th key={c.k}>{c.l}</th>)}<th /></tr></thead>
                <tbody>{ls.map((l, i) => <tr key={i}><td>{i + 1}</td>{linhas.map((c) => <td key={c.k} className={(l._duv || []).includes(c.k) ? 'duvida' : ''}>
                  {c.op ? <select value={l[c.k] ?? ''} aria-label={`${c.l} lida linha ${i + 1}`} onChange={(e) => setLs(ls.map((x, j) => (j === i ? { ...x, [c.k]: e.target.value } : x)))}><option value="">—</option>{[...new Set([...c.op, l[c.k]].filter(Boolean))].map((o) => <option key={o}>{o}</option>)}</select>
                    : <input type={tipoInput(c)} step="any" value={l[c.k] ?? ''} aria-label={`${c.l} lida linha ${i + 1}`} style={{ textAlign: c.t === 'n' ? 'right' : 'left' }} onChange={(e) => setLs(ls.map((x, j) => (j === i ? { ...x, [c.k]: e.target.value } : x)))} />}</td>)}
                  <td><button data-grava type="button" className="link perigo" aria-label={'Remover linha lida ' + (i + 1)} onClick={() => setLs(ls.filter((_, j) => j !== i))}>✕</button></td></tr>)}
                  {!ls.length && <tr><td colSpan={linhas.length + 2} className="vazio">Nenhuma linha lida.</td></tr>}</tbody></table></div>
                <div><button data-grava type="button" className="sec" onClick={() => setLs([...ls, {}])}>+ Linha</button></div></>}
            </div>
          </div>
          <div className="form-acoes"><button type="button" className="sec" onClick={fechar}>Descartar</button><button data-grava type="button" onClick={usar}>Usar estes dados</button></div></>}
      </div>
    </div>, document.body)
}
