// Integrações com sistemas de abastecimento (bomba, comboio, controle de frota) e de balança.
// O que chega pela chave da integração ou por arquivo cai na caixa de entrada; vira lançamento quando uma pessoa confere
// (ou sozinho, se a empresa ligar a regra "lançar sozinho o que chega completo").
import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { lerPlanilha } from '../lib/importar'
import { useApp } from '../App'
import { useDados, Erro, Carregando, Selo, Modal, num, dataBR, dataHora, hojeISO, tentar, avisar, confirmar, perguntar, baixarCSV } from '../lib/util'
import { abasDe, abaValida, SemAbas } from '../lib/ferramentas'

const TIPO = { abastecimento: 'Abastecimento', pesagem: 'Pesagem' }
const ORIGEM = { tanque: 'Tanque da obra', comboio: 'Comboio', posto: 'Posto', cartao: 'Cartão combustível' }
const URL_FUNCAO = `${import.meta.env.VITE_SUPABASE_URL || ''}/functions/v1/integracao`
const EXEMPLO = {
  abastecimento: { tipo: 'abastecimento', itens: [{ id: '1001', data: '2026-12-22', hora: '07:40', equipamento: 'EQ-01', litros: 85.5, medidor: 1530.5, tanque: 'Tanque 1', responsavel: 'Frentista', encerrante_ini: 10000, encerrante_fim: 10085.5 }] },
  pesagem: { tipo: 'pesagem', itens: [{ ticket: 'TK-501', data: '2026-12-22', hora: '09:15', placa: 'ABC1D23', bruto: 41250, tara: 15100, unidade: 'kg', material: 'Brita 1', cnpj: '00.000.000/0000-00', motorista: 'Nome do motorista', sentido: 'entrada' }] },
}
const COLUNAS = {
  abastecimento: ['data', 'hora', 'equipamento', 'litros', 'medidor', 'tanque', 'responsavel', 'encerrante_ini', 'encerrante_fim', 'id'],
  pesagem: ['ticket', 'data', 'hora', 'placa', 'bruto', 'tara', 'liquido', 'unidade', 'material', 'fornecedor', 'cnpj', 'motorista', 'transportador', 'sentido'],
}
const guia = (chave) => `EAR · DAS Engenharia — entrega de registros por integração

Endereço (POST, JSON): ${URL_FUNCAO}
Cabeçalho: x-chave: ${chave || '<chave da integração>'}
Até 500 registros por chamada. Reenviar o mesmo registro não duplica (abastecimento: campo "id"; pesagem: ticket + data).

ABASTECIMENTO  {"tipo":"abastecimento","itens":[ ... ]}
  obrigatórios: data (AAAA-MM-DD ou DD/MM/AAAA), equipamento (código de frota, prefixo ou placa), litros
  opcionais: id, hora (HH:MM), medidor (horímetro ou odômetro), encerrante_ini, encerrante_fim, tanque, responsavel, produto
  exemplo: ${JSON.stringify(EXEMPLO.abastecimento)}

PESAGEM  {"tipo":"pesagem","itens":[ ... ]}
  obrigatórios: data, ticket, liquido (ou bruto e tara)
  opcionais: hora, placa, unidade ("kg" ou "t"), material, fornecedor, cnpj, motorista, transportador, sentido ("entrada" = material que chega; "saida" = massa que sai da usina)
  exemplo: ${JSON.stringify(EXEMPLO.pesagem)}

Resposta: {"recebidos": n, "repetidos": n, "lancados_sozinhos": n, "recusados": [{"linha": n, "motivo": "..."}]}
Erros: 401 chave inválida ou revogada · 400 pedido fora do formato · 429 limite diário da integração.

Teste rápido:
curl -X POST "${URL_FUNCAO}" -H "Content-Type: application/json" -H "x-chave: ${chave || '<chave>'}" -d '${JSON.stringify(EXEMPLO.abastecimento)}'
`
const copiar = (t, msg) => navigator.clipboard.writeText(t).then(() => avisar(msg, 'ok'), () => avisar('Não foi possível copiar. Selecione o texto e copie.'))

export default function Integracoes() {
  const { obra, eh, servicos, regra, consulta } = useApp()
  const gere = eh('diretor', 'engenheiro')
  const abas = abasDe('integracoes', { importar: !consulta, chaves: gere }); const [abaEsc, setAba] = useState('caixa'); const aba = abaValida(abas, abaEsc); const [sit, setSit] = useState('pendente'); const [conf, setConf] = useState(null); const [ocupado, setOcupado] = useState(false)
  const { dados, erro, recarregar } = useDados(async () => {
    const [caixa, eqs, deps, forn, ins, chaves] = await Promise.all([q(sb.rpc('integracao_caixa', { p_obra: obra.id, p_situacao: sit })),
      sb.from('equipamentos').select('id, codigo, placa, descricao, servico, ativo').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('codigo').then((r) => r.data || []),
      sb.from('depositos').select('id, nome, tipo, insumo_id, ativo').eq('obra_id', obra.id).order('nome').then((r) => r.data || []),
      sb.from('fornecedores').select('id, razao, cnpj').order('razao').then((r) => r.data || []), sb.from('insumos').select('id, codigo, descricao, unidade').order('codigo').then((r) => r.data || []),
      gere ? q(sb.from('integracao_chaves').select('id, nome, tipos, final, padroes, ativa, criada_por, criada_em, revogada_por, revogada_em, ultimo_uso, recebidos').eq('obra_id', obra.id).order('criada_em', { ascending: false })) : []])
    return { caixa, eqs, deps, forn, ins, chaves }
  }, [obra.id, sit])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const { caixa, eqs, deps, forn, ins, chaves } = dados
  const prontos = sit === 'pendente' ? caixa.filter((r) => r.pode_lancar && r.sugestao?.completo && !r.sugestao?.alerta) : []
  const semExtras = (s) => { const { completo, alerta, equipamento, ...r } = s || {}; return r }
  const lancarProntos = async () => {
    if (!(await confirmar(`${prontos.length} registro(s) casam com os cadastros e não têm alerta. Eles serão lançados como estão: abastecimento no equipamento e no tanque sugeridos, pesagem no fornecedor, material e depósito sugeridos.`, { titulo: 'Lançar os completos', ok: 'Lançar' }))) return
    setOcupado(true); let ok = 0; const falhas = []
    for (const r of prontos) { const x = await sb.rpc('integracao_lancar', { p_id: r.id, p_dados: semExtras(r.sugestao) }); if (x.error) falhas.push(x.error.message); else ok++ }
    setOcupado(false); recarregar()
    avisar(`${ok} registro(s) lançado(s).${falhas.length ? ` ${falhas.length} ficaram na caixa: ${[...new Set(falhas)].slice(0, 2).join(' · ')}` : ''}`, falhas.length ? 'alerta' : 'ok') }
  const ignorar = async (r) => { const x = await perguntar('Não lançar este registro', [{ k: 'm', label: 'Motivo', req: true }], { msg: 'O registro sai da lista de pendentes e fica guardado como ignorado, com o motivo. Pode ser reaberto depois.', ok: 'Ignorar' })
    x && tentar(() => q(sb.rpc('integracao_ignorar', { p_id: r.id, p_motivo: x.m })), recarregar, 'Registro ignorado.') }
  const reabrir = (r) => tentar(() => q(sb.rpc('integracao_reabrir', { p_id: r.id })), recarregar, 'Registro de volta à conferência.')
  const ident = (r) => (r.tipo === 'abastecimento' ? <><b>{r.dados.equipamento}</b>{r.dados.tanque ? ' · ' + r.dados.tanque : ''}</> : <><b>Ticket {r.dados.ticket}</b>{r.dados.placa ? ' · ' + r.dados.placa : ''}{r.dados.material ? ' · ' + r.dados.material : ''}{r.dados.fornecedor ? ' · ' + r.dados.fornecedor : ''}</>)
  const destino = (r) => ({ equip_apontamentos: 'abastecimento do equipamento', entradas_material: 'entrada de material por ticket', fichas: 'ficha de usina do dia' }[r.ref_tabela] || '')
  const sugere = (r) => { const s = r.sugestao || {}; const falta = []
    if (r.tipo === 'abastecimento') { if (!s.equipamento_id) falta.push('equipamento'); if (!s.servico) falta.push('serviço'); if (!s.deposito_id && s.origem !== 'posto') falta.push('tanque') }
    else if (s.destino === 'usina') { if (!s.servico) falta.push('serviço') }
    else { if (!s.fornecedor_id) falta.push('fornecedor'); if (!s.insumo_id) falta.push('material'); if (!s.deposito_id) falta.push('depósito'); if (!s.servico) falta.push('serviço') }
    return <>{s.alerta && <><Selo tom="ruim">{s.alerta}</Selo> </>}{falta.length ? <Selo tom="alerta">Falta escolher: {falta.join(', ')}</Selo> : <Selo tom="ok">Casa com os cadastros</Selo>}{r.mensagem && <><br /><small className="neg">{r.mensagem}</small></>}</> }

  if (!abas.length) return <SemAbas />
  return (<>
    <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>

    {aba === 'caixa' && <section className="bloco">
      <div className="bloco-topo"><h3>Recebidos dos sistemas de bomba e de balança</h3>
        <div className="linha"><select value={sit} onChange={(e) => setSit(e.target.value)} aria-label="Situação"><option value="pendente">Aguardando conferência</option><option value="lancado">Lançados</option><option value="ignorado">Ignorados</option></select>
          {prontos.length > 0 && <button data-grava disabled={ocupado} onClick={lancarProntos}>{ocupado ? 'Lançando…' : `Lançar os ${prontos.length} completos`}</button>}</div></div>
      <p className="nota">Cada registro que chega pela chave da integração ou por arquivo fica aqui até ser conferido. Abastecimento vira lançamento no equipamento (e baixa o tanque); pesagem de entrada vira entrada de material por ticket; pesagem de saída vira linha da ficha de usina do dia. {regra('integracao_lancar_sozinho', false) === true ? 'A regra “lançar sozinho o que chega completo” está ligada: só fica pendente o que não casou com os cadastros ou levantou alerta.' : 'Nada é lançado sem uma pessoa confirmar (a regra “lançar sozinho o que chega completo” está desligada).'}</p>
      <div className="rolagem"><table className="int-caixa"><colgroup><col style={{ width: 158 }} /><col style={{ width: 104 }} /><col /><col style={{ width: 104 }} /><col style={{ width: '27%' }} /><col style={{ width: 150 }} /></colgroup><thead><tr><th>Tipo</th><th>Data</th><th>Registro</th><th className="dir">Quantidade</th><th>{sit === 'pendente' ? 'Conferência' : sit === 'lancado' ? 'Lançado' : 'Motivo'}</th><th /></tr></thead>
        <tbody>{caixa.map((r) => <tr key={r.id}><td><Selo tom={r.tipo === 'pesagem' ? 'azul' : ''}>{TIPO[r.tipo]}{r.tipo === 'pesagem' ? (r.dados.sentido === 'saida' ? ' · saída' : ' · entrada') : ''}</Selo></td>
          <td>{dataBR(r.dados.data)}{r.dados.hora ? ' ' + r.dados.hora : ''}</td><td>{ident(r)}<br /><small>de {r.origem} · recebido em {dataHora(r.recebido_em)}</small></td><td className="dir">{r.tipo === 'abastecimento' ? `${num(r.dados.litros, 1)} L` : `${num(r.dados.liquido, 3)} t`}</td>
          <td>{sit === 'pendente' ? sugere(r) : sit === 'lancado' ? <>{r.automatico ? <Selo tom="azul">sozinho, pela regra</Selo> : <>por {r.tratado_por}</>} em {dataHora(r.tratado_em)}<br /><small>{destino(r)}</small></> : <>{r.mensagem}<br /><small>{r.tratado_por} · {dataHora(r.tratado_em)}</small></>}</td>
          <td className="acoes int-acoes">{r.pode_lancar && sit === 'pendente' && <><button data-grava className="link" onClick={() => setConf(r)}>Conferir e lançar</button><button data-grava className="link perigo" onClick={() => ignorar(r)}>Ignorar</button></>}
            {r.pode_lancar && sit !== 'pendente' && <button data-grava className="link" onClick={() => reabrir(r)} title={sit === 'lancado' ? 'Só reabre depois que o lançamento criado for excluído na tela de origem' : ''}>Reabrir</button>}</td></tr>)}
          {!caixa.length && <tr><td colSpan="6" className="vazio">{sit === 'pendente' ? 'Nada aguardando conferência.' : 'Nenhum registro nesta situação.'}</td></tr>}</tbody></table></div>
    </section>}

    {aba === 'importar' && !consulta && <Importar obra={obra} podeAb={eh('diretor', 'engenheiro', 'adm_equip')} aoImportar={() => { setSit('pendente'); recarregar() }} />}

    {aba === 'chaves' && gere && <Chaves consulta={consulta} obra={obra} chaves={chaves} deps={deps} forn={forn} ins={ins} servicos={servicos} recarregar={recarregar} />}

    {conf && <Conferir r={conf} eqs={eqs} deps={deps} forn={forn} ins={ins} servicos={servicos} onClose={() => setConf(null)} feito={() => { setConf(null); recarregar() }} />}
  </>)
}

// conferência de um registro: a pessoa confirma ou corrige o que o sistema sugeriu e só então o lançamento é criado
function Conferir({ r, eqs, deps, forn, ins, servicos, onClose, feito }) {
  const d = r.dados; const s = r.sugestao || {}; const ab = r.tipo === 'abastecimento'
  const [f, setF] = useState(() => (ab ? { data: d.data, hora: d.hora || '', equipamento_id: s.equipamento_id || '', servico: s.servico || '', litros: String(d.litros ?? '').replace('.', ','), medidor: d.medidor != null ? String(d.medidor).replace('.', ',') : '', origem: s.origem || 'tanque',
    deposito_id: s.deposito_id || '', encerrante_ini: d.encerrante_ini != null ? String(d.encerrante_ini).replace('.', ',') : '', encerrante_fim: d.encerrante_fim != null ? String(d.encerrante_fim).replace('.', ',') : '', responsavel: d.responsavel || '' }
    : { destino: s.destino || 'entrada', data: d.data, hora: d.hora || '', servico: s.servico || '', fornecedor_id: s.fornecedor_id || '', insumo_id: s.insumo_id || '', deposito_id: s.deposito_id || '', quantidade: String(d.liquido ?? '').replace('.', ','), placa: d.placa || '', motorista: d.motorista || '',
      transportador: d.transportador || '', faixa: '' }))
  const c = (k) => ({ value: f[k], onChange: (e) => setF({ ...f, [k]: e.target.value }) })
  const tanques = deps.filter((x) => x.insumo_id && x.ativo !== false); const doTanque = ['tanque', 'comboio'].includes(f.origem); const insumo = ins.find((i) => i.id === f.insumo_id)
  const lancar = (e) => { e.preventDefault()
    const dados = ab ? { ...f, deposito_id: doTanque ? f.deposito_id : '' } : f.destino === 'usina' ? { destino: 'usina', data: f.data, hora: f.hora, servico: f.servico, placa: f.placa, motorista: f.motorista, transportador: f.transportador, faixa: f.faixa }
      : { destino: 'entrada', data: f.data, servico: f.servico, fornecedor_id: f.fornecedor_id, insumo_id: f.insumo_id, deposito_id: f.deposito_id, quantidade: f.quantidade, placa: f.placa, motorista: f.motorista }
    tentar(() => q(sb.rpc('integracao_lancar', { p_id: r.id, p_dados: dados })), feito, ab ? 'Abastecimento lançado.' : f.destino === 'usina' ? 'Ticket incluído na ficha de usina do dia.' : 'Entrada de material lançada.') }
  return (<Modal titulo={ab ? `Conferir abastecimento · ${d.equipamento}` : `Conferir pesagem · ticket ${d.ticket}`} onClose={onClose} largo>
    <p className="nota">Recebido de <b>{r.origem}</b> em {dataHora(r.recebido_em)}. {ab ? `Veio: ${d.equipamento} · ${num(d.litros, 1)} L${d.tanque ? ' · ' + d.tanque : ''}${d.medidor != null ? ' · medidor ' + num(d.medidor, 1) : ''}.`
      : `Veio: ${d.bruto != null ? `bruto ${num(d.bruto, 3)} t, tara ${num(d.tara, 3)} t, ` : ''}líquido ${num(d.liquido, 3)} t${d.material ? ' · ' + d.material : ''}${d.fornecedor ? ' · ' + d.fornecedor : ''}${d.cnpj ? ' · CNPJ ' + d.cnpj : ''}.`}</p>
    {s.alerta && <p className="aviso">{s.alerta}</p>}
    <form className="form" onSubmit={lancar}>
      {!ab && <label className="cheio"><span>O que é esta pesagem *</span><select {...c('destino')} aria-label="Destino da pesagem"><option value="entrada">Material que chegou na obra (entrada de material por ticket)</option><option value="usina">Massa que saiu da usina (linha da ficha de usina do dia)</option></select></label>}
      <label><span>Data *</span><input type="date" required max={hojeISO()} {...c('data')} /></label>
      {(ab || f.destino === 'usina') && <label><span>Hora</span><input type="time" {...c('hora')} /></label>}
      {ab && <><label className="cheio"><span>Equipamento do cadastro *</span><select required value={f.equipamento_id} aria-label="Equipamento" onChange={(e) => { const x = eqs.find((y) => y.id === e.target.value); setF({ ...f, equipamento_id: e.target.value, servico: f.servico || x?.servico || '' }) }}>
          <option value="">Escolha…</option>{eqs.filter((x) => x.ativo !== false || x.id === f.equipamento_id).map((x) => <option key={x.id} value={x.id}>{[x.codigo, x.placa].filter(Boolean).join(' · ')} · {x.descricao}</option>)}</select>
          {!s.equipamento_id && <small>O sistema não encontrou “{d.equipamento}” no cadastro de frota (código ou placa).</small>}</label>
        <label><span>Litros *</span><input required inputMode="decimal" {...c('litros')} aria-label="Litros" /></label>
        <label><span>Medidor no abastecimento</span><input inputMode="decimal" {...c('medidor')} aria-label="Medidor" /></label>
        <label><span>Abastecido por *</span><select {...c('origem')} aria-label="Abastecido por">{Object.entries(ORIGEM).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
        {doTanque && <label><span>Tanque *</span><select required {...c('deposito_id')} aria-label="Tanque"><option value="">Escolha…</option>{tanques.map((x) => <option key={x.id} value={x.id}>{x.nome}</option>)}</select><small>Os litros baixam o estoque deste tanque.</small></label>}
        {doTanque && <><label><span>Encerrante inicial</span><input inputMode="decimal" {...c('encerrante_ini')} aria-label="Encerrante inicial" /></label><label><span>Encerrante final</span><input inputMode="decimal" {...c('encerrante_fim')} aria-label="Encerrante final" /></label></>}
        <label><span>Quem abasteceu</span><input {...c('responsavel')} /></label></>}
      {!ab && f.destino === 'entrada' && <><label className="cheio"><span>Fornecedor *</span><select required {...c('fornecedor_id')} aria-label="Fornecedor"><option value="">Escolha…</option>{forn.map((x) => <option key={x.id} value={x.id}>{x.razao}{x.cnpj ? ' · ' + x.cnpj : ''}</option>)}</select></label>
        <label><span>Material *</span><select required {...c('insumo_id')} aria-label="Material"><option value="">Escolha…</option>{ins.map((x) => <option key={x.id} value={x.id}>{x.codigo} · {x.descricao}</option>)}</select></label>
        <label><span>Quantidade *{insumo ? ` (${insumo.unidade})` : ''}</span><input required inputMode="decimal" {...c('quantidade')} aria-label="Quantidade" /><small>A balança mandou {num(d.liquido, 3)} t. A quantidade entra na unidade do material no cadastro{insumo && !/^t/i.test(insumo.unidade || '') ? `: converta para ${insumo.unidade}` : ''}.</small></label>
        <label><span>Depósito *</span><select required {...c('deposito_id')} aria-label="Depósito"><option value="">Escolha…</option>{deps.filter((x) => x.ativo !== false).map((x) => <option key={x.id} value={x.id}>{x.nome} · {x.tipo}</option>)}</select></label></>}
      {!ab && f.destino === 'usina' && <><label><span>Faixa da massa</span><input {...c('faixa')} placeholder="Ex.: C" /></label><label><span>Transportador</span><input {...c('transportador')} /></label>
        <p className="nota cheio">O ticket entra como mais uma linha da ficha de usina deste dia e serviço (a ficha é criada se ainda não existir). A ficha continua aberta: quem confere e lança na produção é o controller, na tela Fichas do apontador.</p></>}
      <label><span>Serviço *</span><select required {...c('servico')} aria-label="Serviço"><option value="">Escolha…</option>{servicos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nome}</option>)}</select></label>
      {!ab && <><label><span>Placa</span><input {...c('placa')} /></label><label><span>Motorista</span><input {...c('motorista')} /></label></>}
      <div className="form-acoes cheio"><button type="button" className="sec" onClick={onClose}>Voltar</button><button data-grava>Lançar</button></div>
    </form></Modal>)
}

// arquivo exportado do sistema de bomba ou da balança (CSV): entra na mesma caixa de entrada
function Importar({ obra, podeAb, aoImportar }) {
  const [tipo, setTipo] = useState(podeAb ? 'abastecimento' : 'pesagem'); const [res, setRes] = useState(null); const [ocupado, setOcupado] = useState(false)
  const ler = async (arq) => { if (!arq) return
    setOcupado(true); setRes(null)
    await tentar(async () => {
      if (!/\.(csv|txt|xlsx)$/i.test(arq.name)) throw new Error('Envie a planilha do Excel (.xlsx) ou um arquivo CSV. O cabeçalho das colunas precisa estar na primeira linha.')
      const tab = (await lerPlanilha(arq)).filter((l) => l.some((x) => String(x).trim())); if (tab.length < 2) throw new Error('O arquivo não tem linhas de dados depois do cabeçalho.')
      const cab = tab[0].map((x) => String(x).trim()); const itens = tab.slice(1).map((l) => Object.fromEntries(cab.map((k, i) => [k, String(l[i] ?? '').trim()]).filter(([k, v]) => k && v !== '')))
      const tot = { recebidos: 0, repetidos: 0, lancados_sozinhos: 0, recusados: [], linhas: itens.length }
      for (let i = 0; i < itens.length; i += 500) { const r = await q(sb.rpc('integracao_importar', { p_obra: obra.id, p_tipo: tipo, p_itens: itens.slice(i, i + 500), p_origem: arq.name }))
        tot.recebidos += r.recebidos; tot.repetidos += r.repetidos; tot.lancados_sozinhos += r.lancados_sozinhos || 0; tot.recusados.push(...(r.recusados || []).map((x) => ({ ...x, linha: x.linha + i }))) }
      setRes(tot); aoImportar()
    })
    setOcupado(false) }
  return (<section className="bloco">
    <div className="bloco-topo"><h3>Importar o arquivo exportado do sistema</h3></div>
    <p className="nota">Para quando o sistema de bomba ou de balança não envia sozinho: exporte o relatório em CSV e envie aqui. As linhas caem na caixa de entrada, com a mesma conferência. Linha já importada antes não entra de novo. O extrato da operadora do cartão combustível continua na tela Equipamentos e diesel.</p>
    <div className="form">
      <label><span>Tipo do arquivo</span><select value={tipo} onChange={(e) => { setTipo(e.target.value); setRes(null) }} aria-label="Tipo do arquivo">{podeAb && <option value="abastecimento">Abastecimentos (bomba, comboio, controle de frota)</option>}<option value="pesagem">Pesagens (balança)</option></select></label>
      <label data-grava><span>Planilha (.xlsx ou CSV)</span><input type="file" accept=".xlsx,.csv,.txt" disabled={ocupado} onChange={(e) => { ler(e.target.files[0]); e.target.value = '' }} aria-label="Arquivo CSV" /></label>
    </div>
    <p className="nota">Colunas reconhecidas ({TIPO[tipo].toLowerCase()}): <b>{COLUNAS[tipo].join(', ')}</b>. Também valem nomes parecidos (prefixo, frota, placa, horímetro, odômetro, peso bruto, peso líquido, produto, emitente…). Datas em DD/MM/AAAA ou AAAA-MM-DD; números com vírgula ou ponto. {tipo === 'pesagem' ? 'Peso em kg ou t: informe a coluna “unidade” ou, sem ela, valor acima de 500 é lido como kg. ' : ''}
      <button data-grava className="link" onClick={() => baixarCSV(`modelo_${tipo}.csv`, COLUNAS[tipo], [COLUNAS[tipo].map((k) => EXEMPLO[tipo].itens[0][k] ?? '')])}>Baixar o modelo</button></p>
    {ocupado && <Carregando texto="Lendo o arquivo…" />}
    {res && <div className={res.recusados.length ? 'aviso' : 'nota'} role="status"><b>{res.linhas} linha(s) lida(s): {res.recebidos} na caixa de entrada{res.lancados_sozinhos ? ` (${res.lancados_sozinhos} lançada(s) sozinha(s) pela regra)` : ''}, {res.repetidos} repetida(s), {res.recusados.length} recusada(s).</b>
      {res.recusados.length > 0 && <ul style={{ margin: '6px 0 0 18px' }}>{res.recusados.slice(0, 30).map((x, i) => <li key={i}>Linha {x.linha + 1} do arquivo: {x.motivo}</li>)}{res.recusados.length > 30 && <li>… e mais {res.recusados.length - 30}.</li>}</ul>}</div>}
  </section>)
}

function Chaves({ obra, chaves, deps, forn, ins, servicos, recarregar, consulta }) {
  const [nova, setNova] = useState(null); const [guiaAberto, setGuiaAberto] = useState(false)
  const camposPadrao = (p = {}) => [
    { k: 'servico', label: 'Serviço padrão', def: p.servico || '', options: [{ v: '', l: '(escolher na conferência)' }, ...servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` }))] },
    { k: 'deposito_id', label: 'Depósito ou tanque padrão', def: p.deposito_id || '', options: [{ v: '', l: '(escolher na conferência)' }, ...deps.filter((d) => d.ativo !== false).map((d) => ({ v: d.id, l: `${d.nome} · ${d.tipo}` }))] },
    { k: 'fornecedor_id', label: 'Fornecedor padrão (balança de um fornecedor só)', def: p.fornecedor_id || '', options: [{ v: '', l: '(pelo CNPJ ou nome que vier)' }, ...forn.map((x) => ({ v: x.id, l: x.razao }))] },
    { k: 'insumo_id', label: 'Material padrão (balança de um material só)', def: p.insumo_id || '', options: [{ v: '', l: '(pelo nome que vier)' }, ...ins.map((x) => ({ v: x.id, l: `${x.codigo} · ${x.descricao}` }))] },
    { k: 'unidade', label: 'Unidade do peso que a balança manda', def: p.unidade || '', options: [{ v: '', l: 'A que vier no registro (ou kg acima de 500)' }, { v: 'kg', l: 'Sempre kg' }, { v: 't', l: 'Sempre toneladas' }] },
    { k: 'destino', label: 'Pesagem sem sentido informado é', def: p.destino || '', options: [{ v: '', l: 'Entrada de material' }, { v: 'usina', l: 'Saída da usina' }] },
    { k: 'origem', label: 'Abastecimento sem tanque reconhecido é de', def: p.origem || '', options: [{ v: '', l: 'Tanque, se houver um só; senão posto' }, { v: 'tanque', l: 'Tanque da obra' }, { v: 'comboio', l: 'Comboio' }, { v: 'posto', l: 'Posto' }] }]
  const limpa = (r) => Object.fromEntries(['servico', 'deposito_id', 'fornecedor_id', 'insumo_id', 'unidade', 'destino', 'origem'].filter((k) => r[k]).map((k) => [k, r[k]]))
  const criar = async () => { const r = await perguntar('Nova chave de integração', [{ k: 'nome', label: 'Sistema de origem (nome para reconhecer na caixa de entrada)', req: true }, { k: 'tipos', label: 'O que este sistema envia', req: true, def: 'abastecimento', options: [{ v: 'abastecimento', l: 'Abastecimentos' }, { v: 'pesagem', l: 'Pesagens' }, { v: 'abastecimento,pesagem', l: 'Os dois' }] }, ...camposPadrao()],
      { msg: 'A chave é a credencial do sistema externo para esta obra. Ela aparece uma única vez, logo depois de criada. Os padrões ajudam o sistema a casar o que chega com os cadastros e podem ser trocados depois.', ok: 'Criar chave' })
    r && tentar(async () => setNova({ nome: r.nome, chave: await q(sb.rpc('integracao_chave_criar', { p_obra: obra.id, p_nome: r.nome, p_tipos: r.tipos.split(','), p_padroes: limpa(r) })) }), recarregar) }
  const padroes = async (k) => { const r = await perguntar(`Padrões de “${k.nome}”`, camposPadrao(k.padroes || {}), { msg: 'Valem para os registros que chegarem a partir de agora e para as sugestões dos que ainda estão pendentes.', ok: 'Gravar' })
    r && tentar(() => q(sb.rpc('integracao_chave_alterar', { p_id: k.id, p_padroes: limpa(r) })), recarregar, 'Padrões gravados.') }
  const revogar = async (k) => (await confirmar(`O sistema “${k.nome}” deixa de conseguir enviar registros na hora. O que já chegou continua na caixa de entrada. Chave revogada não volta: é preciso criar outra.`, { titulo: 'Revogar chave', ok: 'Revogar' })) && tentar(() => q(sb.rpc('integracao_chave_alterar', { p_id: k.id, p_padroes: null, p_ativa: false })), recarregar, 'Chave revogada.')
  return (<section className="bloco">
    <div className="bloco-topo"><h3>Chaves de integração desta obra</h3><div className="linha"><button className="sec" onClick={() => setGuiaAberto(true)}>Instruções para o fornecedor do sistema</button><button data-grava onClick={criar}>Nova chave</button></div></div>
    <p className="nota">Uma chave para cada sistema externo (a bomba do tanque, o comboio, a balança da usina, a balança do fornecedor). Quem tem a chave só consegue entregar registros na caixa de entrada desta obra: não lê nem altera nada do sistema. Endereço de entrega: <code>{URL_FUNCAO}</code></p>
    <div className="rolagem"><table><thead><tr><th>Sistema</th><th>Envia</th><th>Chave</th><th>Situação</th><th>Último envio</th><th className="dir">Registros</th><th /></tr></thead>
      <tbody>{chaves.map((k) => <tr key={k.id}><td><b>{k.nome}</b><br /><small>criada por {k.criada_por} em {dataHora(k.criada_em)}</small></td><td>{k.tipos.map((t) => TIPO[t]).join(' e ')}</td><td><code>ear_…{k.final}</code></td>
        <td>{k.ativa ? <Selo tom="ok">Ativa</Selo> : <><Selo tom="ruim">Revogada</Selo><br /><small>{k.revogada_por} · {dataHora(k.revogada_em)}</small></>}</td><td>{k.ultimo_uso ? dataHora(k.ultimo_uso) : 'nunca usou'}</td><td className="dir">{k.recebidos}</td>
        <td className="acoes">{k.ativa && <><button data-grava className="link" onClick={() => padroes(k)}>Padrões</button><button data-grava className="link perigo" onClick={() => revogar(k)}>Revogar</button></>}</td></tr>)}
        {!chaves.length && <tr><td colSpan="7" className="vazio">Nenhuma chave criada.{!consulta && ' Enquanto isso, os arquivos exportados podem ser enviados na aba Importar arquivo.'}</td></tr>}</tbody></table></div>
    {nova && <Modal titulo={`Chave criada · ${nova.nome}`} onClose={() => setNova(null)} largo>
      <p className="aviso"><b>Copie a chave agora.</b> Ela não será mostrada de novo: o sistema guarda só um resumo dela. Se perder, revogue e crie outra.</p>
      <div className="form"><label className="cheio"><span>Chave (cabeçalho x-chave)</span><input readOnly value={nova.chave} onFocus={(e) => e.target.select()} aria-label="Chave criada" /></label>
        <label className="cheio"><span>Endereço de entrega</span><input readOnly value={URL_FUNCAO} onFocus={(e) => e.target.select()} aria-label="Endereço de entrega" /></label></div>
      <div className="form-acoes"><button className="sec" onClick={() => copiar(guia(nova.chave), 'Instruções com a chave copiadas.')}>Copiar instruções com a chave</button><button onClick={() => copiar(nova.chave, 'Chave copiada.')}>Copiar a chave</button></div></Modal>}
    {guiaAberto && <Modal titulo="Instruções para o fornecedor do sistema" onClose={() => setGuiaAberto(false)} largo>
      <p className="nota">Envie este texto para quem cuida do sistema de bomba ou de balança, junto com a chave criada para ele. A chave vai por canal seguro, nunca por grupo de mensagens.</p>
      <pre className="guia">{guia()}</pre>
      <div className="form-acoes"><button onClick={() => copiar(guia(), 'Instruções copiadas.')}>Copiar instruções</button></div></Modal>}
  </section>)
}
