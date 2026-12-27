import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'
import { Modal, Selo, brl, num, dataBR, dataHora, mesBR, soma, tentar, avisar, perguntar } from '../lib/util'

// Seção 10 das funcionalidades necessárias: o título com fornecedor, dados bancários, item, mês de referência, centro de custo e observação na mesma tela;
// nota, boleto e fotos a um clique; boleto conferido com a soma das ordens de compra; um débito do extrato contra vários títulos.
export const TIPO_ANEXO = { nota: 'Nota', boleto: 'Boleto', comprovante: 'Comprovante', foto: 'Foto', outro: 'Documento' }
export const SIT_BOLETO = { confere: ['Boleto confere', 'ok'], aceito: ['Diferença aceita', 'azul'], maior: ['Boleto maior que as ordens', 'ruim'], menor: ['Boleto menor que as ordens', 'ruim'], sem_titulo: ['Boleto sem título', 'alerta'] }
const REAL = ['aberto', 'programado', 'pendente_aprovacao', 'pago']
const ZERO = '00000000-0000-0000-0000-000000000000'
export const raiz = (t) => t.origem + ':' + String(t.origem_id).split('#')[0]   // a baixa parcial (id#n) pertence ao título de origem
export const ehReal = (t) => REAL.includes(t.situacao)
export const recebeBoleto = (t) => t.tipo === 'pagar' && ehReal(t) && !String(t.origem_id).includes('#')
export const abrirArquivo = (bucket, path) => tentar(async () => { const { data, error } = await sb.storage.from(bucket).createSignedUrl(path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
const subir = async (obraId, arq) => { const p = `${obraId || ZERO}/financeiro/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
  const { error } = await sb.storage.from('anexos').upload(p, arq); if (error) throw new Error(error.message); return p }

// valor e vencimento que vêm na linha digitável (47 dígitos), no código de barras (44) ou na conta de consumo / guia (48)
export const lerLinha = (txt) => { const d = String(txt || '').replace(/\D/g, ''); let valor = null, fator = 0
  if (d.length === 47) { valor = Number(d.slice(37)) / 100; fator = Number(d.slice(33, 37)) }
  else if (d.length === 44 && d[0] !== '8') { valor = Number(d.slice(9, 19)) / 100; fator = Number(d.slice(5, 9)) }
  else if (d.length === 48 || d.length === 44) { const b = d.length === 48 ? d.slice(0, 11) + d.slice(12, 23) + d.slice(24, 35) + d.slice(36, 47) : d; if ('68'.includes(b[2])) valor = Number(b.slice(4, 15)) / 100 }
  let venc = null
  if (fator >= 1000) { const dia = (a, m, dd, n) => new Date(Date.UTC(a, m, dd) + n * 864e5).toISOString().slice(0, 10)   // o fator de vencimento voltou a 1000 em 22/02/2025
    venc = [dia(1997, 9, 7, fator), dia(2025, 1, 22, fator - 1000)].sort((a, b) => Math.abs(new Date(a) - Date.now()) - Math.abs(new Date(b) - Date.now()))[0] }
  return { digitos: d, valor: valor || null, venc, ok: [44, 47, 48].includes(d.length) } }

// todos os documentos de um título, de onde quer que tenham sido anexados
export const docsDe = (t, x) => [
  ...(x.info?.docs || []).map((d) => ({ ...d, de: 'origem' })),
  ...(x.boleto?.path ? [{ tipo: 'boleto', rotulo: 'Boleto' + (x.boleto.numero ? ' ' + x.boleto.numero : ''), bucket: 'anexos', path: x.boleto.path, de: 'boleto' }] : []),
  ...(x.anexos || []).map((a) => ({ tipo: a.tipo, rotulo: a.descricao, bucket: 'anexos', path: a.path, id: a.id, por: a.por, em: a.em, de: 'financeiro' })),
  ...(x.comp ? [{ tipo: 'comprovante', rotulo: 'Comprovante de pagamento', bucket: 'anexos', path: x.comp, de: 'baixa' }] : []),
]
// botões da lista: cada documento abre com um clique
export function ChipsDocs({ docs, max = 4, aoVerTodos }) {
  const n = {}; const rot = docs.map((d) => { n[d.tipo] = (n[d.tipo] || 0) + 1; return [d, n[d.tipo]] })
  return <>{rot.slice(0, max).map(([d, i], j) => <button key={j} className="link chip-doc" title={d.rotulo} onClick={() => abrirArquivo(d.bucket, d.path)}>{TIPO_ANEXO[d.tipo] || 'Documento'}{n[d.tipo] > 1 ? ' ' + i : ''}</button>)}
    {docs.length > max && <button className="link chip-doc" onClick={aoVerTodos}>+{docs.length - max}</button>}</>
}
export const difBoleto = (b) => (b.situacao === 'confere' ? 'confere com a soma das ordens vinculadas' : `${brl(Math.abs(b.dif))} ${b.dif > 0 ? 'a mais' : 'a menos'} que a soma das ordens vinculadas`)

// ---------- detalhe do título: os dados de um lado, os documentos do outro
export function DetalheTitulo({ t, x, rotulos, titulosDe, ordensDe, aoMudar, onClose, aoBoleto, aoProgramar }) {
  const { info, boleto, obs } = x; const docs = docsDe(t, x); const id = String(t.origem_id).split('#')[0]; const real = ehReal(t)
  const anexar = async (arq) => { if (!arq) return
    const r = await perguntar('Anexar ao título', [{ k: 'tipo', label: 'O que é', req: true, def: 'nota', options: ['nota', 'boleto', 'foto', 'comprovante', 'outro'].map((v) => ({ v, l: TIPO_ANEXO[v] })) }, { k: 'd', label: 'Descrição', req: true, def: '' }], { msg: arq.name, ok: 'Anexar' })
    r && tentar(async () => { const p = await subir(t.obra_id, arq); await q(sb.from('fin_anexos').insert({ origem: t.origem, origem_id: id, obra_id: t.obra_id || null, tipo: r.tipo, descricao: r.d, path: p })) }, aoMudar, 'Arquivo anexado.') }
  const remover = async (d) => { const m = await pedirMotivo(`“${d.rotulo}” sai da lista de documentos deste título.`, 'Remover anexo', 'Remover'); m && tentar(() => excluirMotivo('fin_anexos', d.id, m), aoMudar) }
  const anotar = async () => { const r = await perguntar('Observação do financeiro', [{ k: 'obs', label: 'Observação', type: 'textarea', def: obs?.obs || '' }], { msg: 'Fica no título, visível para o financeiro e o diretor. Deixe em branco para apagar.', ok: 'Salvar' })
    r && tentar(() => q(sb.rpc('fin_obs_gravar', { p_origem: t.origem, p_id: id, p_obs: r.obs || '' })), aoMudar) }
  const aceitar = async () => { const r = await perguntar('Aceitar a diferença do boleto', [{ k: 'j', label: 'Por que o boleto difere das ordens de compra', type: 'textarea', req: true }],
      { msg: `Boleto de ${brl(boleto.valor)}: ${difBoleto(boleto)} (${brl(boleto.soma)}). O aceite vale só para esta diferença: se o boleto ou os títulos mudarem, a conferência volta a acusar.`, ok: 'Aceitar diferença' })
    r && tentar(() => q(sb.rpc('fin_boleto_aceitar', { p_id: boleto.id, p_justificativa: r.j })), aoMudar, 'Diferença aceita e registrada.') }
  const cancelar = async () => { const m = await pedirMotivo('O registro do boleto é cancelado e os títulos ficam livres para outro boleto. Os títulos e as baixas não mudam.', 'Cancelar o registro do boleto', 'Cancelar registro'); m && tentar(() => q(sb.rpc('fin_boleto_cancelar', { p_id: boleto.id, p_motivo: m })), aoMudar) }
  const L = ({ r, children }) => (children == null || children === '' || children === false ? null : <tr><th scope="row">{r}</th><td>{children}</td></tr>)
  const vinc = boleto ? titulosDe(boleto) : []; const abertos = vinc.filter((v) => ['aberto', 'programado'].includes(v.situacao))
  return <Modal titulo={`${t.tipo === 'receber' ? 'Título a receber' : 'Título a pagar'} · ${t.favorecido || t.descricao}`} onClose={onClose} largo>
    <div className="fin-det">
      <div>
        <table className="fin-ficha"><tbody>
          <L r={t.tipo === 'receber' ? 'Cliente' : 'Fornecedor / favorecido'}><b>{t.favorecido || '—'}</b>{info?.doc ? <><br /><small className="nota">{info.doc}</small></> : null}</L>
          {t.tipo === 'pagar' && real && <L r="Dados bancários">{info?.banco || <span className="nota">{['folha', 'guia_folha'].includes(t.origem) ? 'Pagamento por colaborador ou guia: sem dados bancários do título.' : 'Sem PIX nem conta no cadastro do favorecido.'}</span>}</L>}
          <L r="Item / descrição">{t.descricao}</L>
          <L r="Documento">{t.documento}</L>
          <L r="Origem">{rotulos.origem(t)} · obra {rotulos.obra(t)}</L>
          <L r="Mês de referência">{info?.referencia ? mesBR(info.referencia) + (info.periodo ? ' · período de ' + info.periodo : '') : null}</L>
          <L r="Centro de custo">{[info?.cc, info?.servico].filter(Boolean).join(' · ') || null}</L>
          <L r="Vencimento">{dataBR(t.vencimento)}</L>
          <L r="Valor"><b>{brl(t.valor)}</b>{t.situacao === 'pago' && Number(t.valor_pago) !== Number(t.valor) ? ` · pago ${brl(t.valor_pago)}` : ''}</L>
          <L r="Situação">{rotulos.situacao(t)}</L>
          <L r="Observação da origem">{info?.obs}</L>
          {real && <tr><th scope="row">Observação do financeiro</th><td>{obs ? <>{obs.obs}<br /><small className="nota">{obs.por} · {dataHora(obs.em)}</small> </> : <span className="nota">Nenhuma. </span>}<button data-grava className="link" onClick={anotar}>{obs ? 'Alterar' : 'Anotar'}</button></td></tr>}
        </tbody></table>
        {info?.itens?.length > 0 && <><h4>Itens</h4>
          <div className="rolagem"><table><thead><tr><th>Item</th><th className="dir">Quantidade</th><th>Serviço · CC</th><th className="dir">Valor</th></tr></thead>
            <tbody>{info.itens.map((i, j) => <tr key={j}><td>{i.descricao}</td><td className="dir">{i.quantidade != null ? num(i.quantidade) + (i.unidade ? ' ' + i.unidade : '') : ''}</td><td>{[i.servico, i.cc].filter(Boolean).join(' · ')}</td><td className="dir">{brl(i.valor)}</td></tr>)}</tbody></table></div></>}
        {info?.ordens?.length > 0 && <><h4>Ordens de compra e requisições deste título</h4>
          <div className="rolagem"><table><thead><tr><th>Número</th><th>Data</th><th>Descrição</th><th className="dir">Valor</th></tr></thead>
            <tbody>{info.ordens.map((o, j) => <tr key={j}><td style={{ whiteSpace: 'nowrap' }}>{o.numero}</td><td>{dataBR(o.data)}</td><td>{o.descricao}{o.efeito === 'desconta' ? <> <Selo tom="azul">abate na medição</Selo></> : null}</td><td className="dir">{brl(o.valor)}</td></tr>)}
              {info.ordens.length > 1 && <tr className="total"><td colSpan="3">Soma</td><td className="dir">{brl(soma(info.ordens, (o) => o.valor))}</td></tr>}</tbody></table></div>
          {info.ordens.some((o) => o.efeito === 'desconta') && t.origem !== 'avulso' && <p className="nota">As requisições marcadas abatem do valor a pagar; por isso a soma pode ser diferente do título.</p>}</>}
      </div>
      <div>
        {t.tipo === 'pagar' && real && <section className="bloco fin-boleto"><div className="bloco-topo"><h4>Boleto</h4>
          {!boleto ? <button data-grava className="sec" onClick={() => aoBoleto(null)}>Registrar boleto</button> : <button data-grava className="sec" onClick={() => aoBoleto(boleto)}>Corrigir</button>}</div>
          {!boleto ? <p className="nota">Registre o valor do boleto para o sistema conferir com a soma das ordens de compra vinculadas antes do pagamento.</p> : <>
            <p><Selo tom={SIT_BOLETO[boleto.situacao][1]}>{SIT_BOLETO[boleto.situacao][0]}</Selo>{' '}<b>{brl(boleto.valor)}</b> · vence em {dataBR(boleto.vencimento)}{boleto.numero ? ' · nº ' + boleto.numero : ''}</p>
            <table><tbody>{vinc.map((v) => <tr key={raiz(v)}><td>{v.documento || v.descricao}<br /><small className="nota">{ordensDe(v) || v.descricao}</small></td><td className="dir">{brl(v.original)}</td></tr>)}
              <tr className="total"><td>Soma das ordens vinculadas</td><td className="dir">{brl(boleto.soma)}</td></tr>
              <tr><td>Valor do boleto</td><td className="dir">{brl(boleto.valor)}</td></tr>
              <tr><td><b>Diferença</b></td><td className={'dir ' + (['maior', 'menor'].includes(boleto.situacao) ? 'neg' : '')}><b>{brl(boleto.dif)}</b></td></tr></tbody></table>
            {['maior', 'menor'].includes(boleto.situacao) && <p className="erro">O boleto está {difBoleto(boleto)}. Confira com o fornecedor antes de pagar, corrija os títulos vinculados ou aceite a diferença com justificativa.</p>}
            {boleto.situacao === 'aceito' && <p className="nota">Diferença de {brl(boleto.dif)} aceita por {boleto.aceite_por} em {dataHora(boleto.aceite_em)}: {boleto.aceite_justificativa}</p>}
            {boleto.linha_digitavel && <p className="nota" style={{ wordBreak: 'break-all' }}>Linha digitável: {boleto.linha_digitavel} <button className="link" onClick={() => navigator.clipboard?.writeText(boleto.linha_digitavel).then(() => avisar('Linha digitável copiada.', 'ok'))}>Copiar</button></p>}
            {boleto.obs && <p className="nota">{boleto.obs}</p>}
            <div className="linha">{boleto.path && <button className="sec" onClick={() => abrirArquivo('anexos', boleto.path)}>Abrir boleto</button>}
              {['maior', 'menor'].includes(boleto.situacao) && <button data-grava className="sec" onClick={aceitar}>Aceitar diferença</button>}
              {abertos.length > 0 && <button data-grava className="sec" onClick={() => aoProgramar(boleto, abertos)}>Programar {abertos.length} título(s) para {dataBR(boleto.vencimento)}</button>}
              <button data-grava className="link perigo" onClick={cancelar}>Cancelar registro</button></div>
            <small className="nota">Registrado por {boleto.criado_por} em {dataHora(boleto.criado_em)}.</small></>}
        </section>}
        <section className="bloco"><div className="bloco-topo"><h4>Nota, boleto e fotos</h4>
          {real && <label data-grava className="botao sec">Anexar arquivo<input type="file" accept=".pdf,image/*" hidden onChange={(e) => { anexar(e.target.files[0]); e.target.value = '' }} aria-label="Anexar arquivo ao título" /></label>}</div>
          <table><tbody>{docs.map((d, j) => <tr key={j}><td><Selo>{TIPO_ANEXO[d.tipo] || 'Documento'}</Selo></td><td>{d.rotulo}<br /><small className="nota">{{ origem: 'anexado na origem do lançamento', boleto: 'arquivo do boleto registrado', baixa: 'anexado na baixa', financeiro: `${d.por || 'financeiro'} · ${dataHora(d.em)}` }[d.de]}</small></td>
            <td className="acoes"><button className="link" onClick={() => abrirArquivo(d.bucket, d.path)}>Abrir</button>{d.de === 'financeiro' && <button data-grava className="link perigo" onClick={() => remover(d)}>Remover</button>}</td></tr>)}
            {!docs.length && <tr><td className="vazio">Nenhum documento neste título.</td></tr>}</tbody></table>
        </section>
      </div>
    </div>
    <div className="form-acoes"><button onClick={onClose}>Fechar</button></div>
  </Modal>
}

// ---------- registro do boleto: o valor do boleto contra a soma das ordens de compra dos títulos marcados
export function BoletoForm({ boleto, marcados, candidatos, tolerancia, ordensDe, aoSalvar, onClose }) {
  const [m, setM] = useState(() => Object.fromEntries(marcados.map((k) => [k, true])))
  const [f, setF] = useState({ valor: boleto ? String(boleto.valor) : '', venc: boleto?.vencimento || '', numero: boleto?.numero || '', linha: boleto?.linha_digitavel || '', obs: boleto?.obs || '' }); const [arq, setArq] = useState(null); const [lido, setLido] = useState(false)
  const sel = candidatos.filter((c) => m[raiz(c)]); const total = soma(sel, (c) => c.original); const v = Math.round((Number(f.valor) || 0) * 100) / 100; const dif = Math.round((v - total) * 100) / 100
  const L = lerLinha(f.linha)
  const mudaLinha = (txt) => { const l = lerLinha(txt); setF((a) => ({ ...a, linha: txt, ...(l.valor ? { valor: String(l.valor) } : {}), ...(l.venc ? { venc: l.venc } : {}) })); setLido(!!(l.valor || l.venc)) }
  const salvar = (e) => { e.preventDefault()
    tentar(async () => { const path = arq ? await subir(sel[0]?.obra_id, arq) : null
      await q(sb.rpc('fin_boleto_gravar', { p_id: boleto?.id || null, p_titulos: sel.map((c) => ({ origem: c.origem, origem_id: c.origem_id })), p_valor: v, p_vencimento: f.venc, p_numero: f.numero || null, p_linha: f.linha || null, p_path: path, p_obs: f.obs || null }))
      avisar(Math.abs(dif) <= tolerancia ? 'Boleto registrado: confere com a soma das ordens de compra.' : `Boleto registrado com diferença de ${brl(dif)} para a soma das ordens de compra.`, Math.abs(dif) <= tolerancia ? 'ok' : 'alerta'); aoSalvar() }) }
  return <Modal titulo={boleto ? 'Corrigir boleto' : 'Registrar boleto'} onClose={onClose} largo>
    <form onSubmit={salvar}>
      <p className="nota">Marque os títulos que este boleto paga. O sistema soma as ordens de compra desses títulos e compara com o valor do boleto.</p>
      <div className="rolagem" style={{ maxHeight: 260 }}><table>
        <thead><tr><th /><th>Vencimento</th><th>Título</th><th>Ordens de compra</th><th className="dir">Valor</th></tr></thead>
        <tbody>{candidatos.map((c) => <tr key={raiz(c)}><td><input type="checkbox" checked={!!m[raiz(c)]} onChange={(e) => setM({ ...m, [raiz(c)]: e.target.checked })} aria-label={'Vincular ' + (c.documento || c.descricao)} /></td>
          <td style={{ whiteSpace: 'nowrap' }}>{dataBR(c.vencimento)}</td><td>{c.documento || c.descricao}{c.situacao === 'pago' ? <> <Selo tom="ok">pago</Selo></> : null}</td><td>{ordensDe(c) || <span className="nota">{c.descricao}</span>}</td><td className="dir">{brl(c.original)}</td></tr>)}
          <tr className="total"><td colSpan="4">Soma das ordens dos {sel.length} título(s) marcado(s)</td><td className="dir">{brl(total)}</td></tr></tbody></table></div>
      <div className="form" style={{ gridTemplateColumns: 'repeat(auto-fit, minmax(190px, 1fr))' }}>
        <label style={{ gridColumn: '1 / -1' }}><span>Linha digitável ou código de barras</span><input value={f.linha} onChange={(e) => mudaLinha(e.target.value)} inputMode="numeric" placeholder="Cole aqui: o valor e o vencimento são lidos sozinhos" aria-label="Linha digitável" />
          {f.linha && <small className={L.ok ? 'nota' : 'erro'}>{L.ok ? (lido ? 'Valor e vencimento lidos da linha digitável; confira com o boleto.' : `${L.digitos.length} dígitos.`) : `${L.digitos.length} dígitos: o boleto tem 47 (ou 48 em conta de consumo e guia; 44 no código de barras).`}</small>}</label>
        <label><span>Valor do boleto (R$) *</span><input type="number" step="0.01" min="0.01" required value={f.valor} onChange={(e) => setF({ ...f, valor: e.target.value })} aria-label="Valor do boleto" /></label>
        <label><span>Vencimento *</span><input type="date" required value={f.venc} onChange={(e) => setF({ ...f, venc: e.target.value })} aria-label="Vencimento do boleto" /></label>
        <label><span>Número do documento</span><input value={f.numero} onChange={(e) => setF({ ...f, numero: e.target.value })} aria-label="Número do boleto" /></label>
        <label><span>Arquivo do boleto (PDF ou foto){boleto?.path ? ' · já anexado' : ''}</span><input type="file" accept=".pdf,image/*" onChange={(e) => setArq(e.target.files[0] || null)} aria-label="Arquivo do boleto" /></label>
        <label style={{ gridColumn: '1 / -1' }}><span>Observação</span><input value={f.obs} onChange={(e) => setF({ ...f, obs: e.target.value })} aria-label="Observação do boleto" /></label>
      </div>
      {v > 0 && sel.length > 0 && <p className={Math.abs(dif) <= tolerancia ? 'nota' : 'erro'} role="status">Boleto de {brl(v)} × ordens de {brl(total)}: {Math.abs(dif) <= tolerancia ? (dif === 0 ? 'confere.' : `diferença de ${brl(dif)}, dentro da tolerância de ${brl(tolerancia)}.`) : `o boleto está ${brl(Math.abs(dif))} ${dif > 0 ? 'acima' : 'abaixo'} da soma. Pode gravar assim: o título fica marcado como divergente até a diferença ser corrigida ou aceita.`}</p>}
      <div className="form-acoes"><button type="button" className="sec" onClick={onClose}>Cancelar</button><button data-grava className="confirma" disabled={!sel.length || !(v > 0) || !f.venc}>{boleto ? 'Salvar boleto' : 'Registrar boleto'}</button></div>
    </form>
  </Modal>
}

// ---------- conciliação: um lançamento do extrato contra vários títulos já baixados na conta
export function ConciliarVarios({ e, candidatos, sugeridos, aoSalvar, onClose }) {
  const [m, setM] = useState(() => Object.fromEntries(sugeridos.map((k) => [k, true]))); const [busca, setBusca] = useState('')
  const k = (t) => t.origem + ':' + t.origem_id; const sinal = (t) => (t.tipo === 'receber' ? 1 : -1) * t.valor_pago
  const sel = candidatos.filter((t) => m[k(t)]); const total = Math.round(soma(sel, sinal) * 100) / 100; const falta = Math.round((Number(e.valor) - total) * 100) / 100
  const txt = busca.trim().toLowerCase(); const lista = candidatos.filter((t) => m[k(t)] || !txt || [t.favorecido, t.documento, t.descricao].some((s) => String(s || '').toLowerCase().includes(txt)))
  const salvar = () => tentar(() => q(sb.rpc('fin_conciliar', { p_extrato: e.id, p_refs: sel.map(k) })), aoSalvar, `Lançamento conciliado com ${sel.length} título(s).`)
  return <Modal titulo="Conciliar com vários títulos" onClose={onClose} largo>
    <p><b>{dataBR(e.data)}</b> · {e.memo} · <b className={e.valor < 0 ? 'neg' : 'pos'}>{brl(e.valor)}</b></p>
    <div className="linha"><input className="busca" placeholder="Filtrar por favorecido ou documento" value={busca} onChange={(x) => setBusca(x.target.value)} aria-label="Filtrar títulos" /><span className="nota">Só aparecem baixas desta conta, do mesmo sentido, ainda sem conciliação e a até 10 dias do lançamento.</span></div>
    <div className="rolagem" style={{ maxHeight: 340 }}><table>
      <thead><tr><th /><th>Baixa</th><th>Favorecido / cliente</th><th>Título</th><th className="dir">Valor pago</th></tr></thead>
      <tbody>{lista.map((t) => <tr key={k(t)}><td><input type="checkbox" checked={!!m[k(t)]} onChange={(x) => setM({ ...m, [k(t)]: x.target.checked })} aria-label={'Marcar ' + (t.documento || t.descricao)} /></td>
        <td style={{ whiteSpace: 'nowrap' }}>{dataBR(t.pago_em)}</td><td>{t.favorecido || '—'}</td><td style={{ maxWidth: 420 }}>{t.documento || t.descricao}{String(t.origem_id).includes('#') ? <> <Selo>parcial</Selo></> : null}{t.documento && <><br /><small className="nota">{String(t.descricao).slice(0, 90)}</small></>}</td><td className="dir">{brl(t.valor_pago)}</td></tr>)}
        {!lista.length && <tr><td colSpan="5" className="vazio">Nenhuma baixa disponível nesta conta perto desta data. Dê a baixa dos títulos antes de conciliar.</td></tr>}</tbody></table></div>
    <p className={falta === 0 && sel.length ? 'nota' : 'erro'} role="status">{sel.length} título(s) marcado(s) somam {brl(Math.abs(total))}. {falta === 0 && sel.length ? 'Fecha com o lançamento do extrato.' : `Diferença de ${brl(Math.abs(falta))} para o lançamento do extrato.`}</p>
    <div className="form-acoes"><button className="sec" onClick={onClose}>Cancelar</button><button data-grava disabled={falta !== 0 || !sel.length} onClick={salvar}>Conciliar {sel.length} título(s)</button></div>
  </Modal>
}
