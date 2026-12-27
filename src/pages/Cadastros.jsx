import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, brl, num, dataBR, tentar, avisar, perguntar } from '../lib/util'
import { useApp } from '../App'
import Indices from './Indices'
import { Anexos } from '../lib/Anexos'

const REGIMES = ['Lucro presumido', 'Lucro real', 'Simples Nacional', 'Consórcio / SCP'].map((v) => ({ v, l: v }))

// Cadastros incompletos da obra: o que já impede lançamentos (trava) e o que deixa relatórios e cálculos sem base (aviso)
function Pendencias() {
  const { obra, regra } = useApp()
  const { dados, erro } = useDados(() => q(sb.rpc('cadastro_pendencias', { p_obra: obra.id })), [obra.id])
  const travaOn = regra('trava_cadastro_incompleto', true) !== false
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const grupos = [...new Set(dados.map((d) => d.grupo))]; const nT = dados.filter((d) => d.gravidade === 'trava').length
  return <section className="bloco"><div className="bloco-topo"><h3>Pendências de cadastro em {obra.codigo}</h3><span className="linha">{nT > 0 && <Selo tom="ruim">{nT} para corrigir</Selo>}{dados.length - nT > 0 && <Selo tom="alerta">{dados.length - nT} para completar</Selo>}{!dados.length && <Selo tom="ok">tudo completo</Selo>}</span></div>
    <p className="nota">{travaOn ? 'O sistema não aceita cadastro novo incompleto (fornecedor sem CNPJ ou CPF, trecho sem estacas, equipamento alugado sem locador e valor) nem compra ou contrato com fornecedor sem documento.' : 'As travas de cadastro incompleto estão desligadas em Regras da empresa: o sistema só avisa.'} Esta lista mostra o que já estava cadastrado antes e ainda falta completar. “Corrigir” impede novos lançamentos ou tira o item dos relatórios; “completar” deixa algum cálculo sem base.</p>
    <div className="rolagem"><table><thead><tr><th>Situação</th><th>Cadastro</th><th>Item</th><th>O que falta</th><th>Onde resolver</th></tr></thead>
      <tbody>{grupos.flatMap((g) => dados.filter((d) => d.grupo === g).map((d, i) => <tr key={g + i}><td><Selo tom={d.gravidade === 'trava' ? 'ruim' : 'alerta'}>{d.gravidade === 'trava' ? 'corrigir' : 'completar'}</Selo></td><td>{d.grupo}</td><td>{d.item}</td><td>{d.falta}</td><td>{d.onde}</td></tr>))}
        {!dados.length && <tr><td colSpan="5" className="vazio">Nenhuma pendência de cadastro nesta obra.</td></tr>}</tbody></table></div></section>
}

// caminhões e equipamentos de carreteiros e locadores: cada placa com o seu volume e a forma de pagamento
function VeiculosTerceiros({ edita }) {
  const { dados: forn } = useDados(() => q(sb.from('fornecedores').select('id, razao').order('razao')), [])
  return <Crud table="veiculos_terceiros" importavel={false} titulo="Veículos de terceiros (carreteiros)" order="placa" podeEditar={edita} podeExcluir={false}
    antesSalvar={(r) => ({ ...r, placa: String(r.placa || '').trim().toUpperCase() })} cols={[
      { k: 'placa', label: 'Placa', req: true }, { k: 'prefixo', label: 'Prefixo / frota' }, { k: 'descricao', label: 'Descrição', hide: true },
      { k: 'fornecedor_id', label: 'Transportador', type: 'select', req: true, options: (forn || []).map((f) => ({ v: f.id, l: f.razao })), fmt: (v) => (forn || []).find((f) => f.id === v)?.razao || '—' },
      { k: 'cubagem_m3', label: 'Volume da caçamba (m³)', type: 'number' },
      { k: 'modalidade', label: 'Pagamento por', type: 'select', req: true, def: 'momento', options: [['momento', 'Momento de transporte (m³·km ou t·km)'], ['viagem', 'Viagem'], ['diaria', 'Diária'], ['hora', 'Hora trabalhada']].map(([v, l]) => ({ v, l })), fmt: (v) => ({ momento: 'momento', viagem: 'viagem', diaria: 'diária', hora: 'hora' }[v] || v) },
      { k: 'preco', label: 'Preço (R$ por unidade)', type: 'number', req: true, def: 0, dica: 'Em branco ou zero no pagamento por momento: vale o preço por km do cadastro do transportador.' },
      { k: 'preco_locacao', label: 'Composição do preço: locação (R$)', type: 'number', hide: true, dica: 'Opcional: quanto do preço é locação do veículo.' }, { k: 'preco_operador', label: 'Composição: operador (R$)', type: 'number', hide: true }, { k: 'preco_diesel', label: 'Composição: diesel (R$)', type: 'number', hide: true, dica: 'Em branco quando o diesel não está incluso no preço.' },
      { k: 'ativo', label: 'Ativo', type: 'bool', def: true }]} />
}

// média das alturas digitadas como na ficha de cubagem: "1,20; 1,22; 1,18"
const mediaAlturas = (t) => { const v = String(t || '').split(/[;\s]+/).map((x) => Number(x.replace(',', '.'))).filter((x) => x > 0); return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null }

// Cubagem medida da caçamba: cada medição vale a partir da sua data; as viagens anteriores continuam com a cubagem que valia no dia
export function Cubagens({ edita, veiculos, equipamentos }) {
  const alvo = [...(veiculos || []).map((v) => ({ v: 'v:' + v.id, l: `${v.placa}${v.prefixo ? ' · ' + v.prefixo : ''} (terceiro)` })), ...(equipamentos || []).map((e) => ({ v: 'e:' + e.id, l: `${e.codigo}${e.placa ? ' · ' + e.placa : ''} (frota)` }))]
  const nomeAlvo = (r) => alvo.find((a) => a.v === (r.veiculo_id ? 'v:' + r.veiculo_id : 'e:' + r.equipamento_id))?.l || '—'
  return <><Crud table="cubagens" importavel={false} titulo="Cubagem dos caminhões (medidas da caçamba)" order="data" asc={false} podeEditar={edita} vazio="Nenhuma cubagem medida. Sem medição, vale o volume digitado no cadastro do veículo."
    antesSalvar={(r) => { const { alvo: a, ...x } = r; const m = mediaAlturas(x.alturas)
      if (!a && !x.veiculo_id && !x.equipamento_id) throw new Error('Escolha o caminhão.')
      if (a) { x.veiculo_id = a.startsWith('v:') ? a.slice(2) : null; x.equipamento_id = a.startsWith('e:') ? a.slice(2) : null }
      if (!m) throw new Error('Informe as alturas medidas, em metros, separadas por ponto e vírgula. Ex.: 1,20; 1,22; 1,18')
      delete x.volume_m3; return { ...x, altura_m: Math.round(m * 1000) / 1000, placa_carreta: x.placa_carreta ? String(x.placa_carreta).trim().toUpperCase() : null } }}
    cols={[
      { k: 'alvo', label: 'Caminhão', type: 'select', req: true, options: alvo, fmt: (_, r) => nomeAlvo(r), virtual: (r) => (r.veiculo_id ? 'v:' + r.veiculo_id : r.equipamento_id ? 'e:' + r.equipamento_id : '') },
      { k: 'data', label: 'Data da medição (vale a partir de)', type: 'date', req: true }, { k: 'hora', label: 'Hora da medição', type: 'time', hide: true, fmt: (v) => (v ? String(v).slice(0, 5) : '—') },
      { k: 'comprimento_m', label: 'Comprimento da caçamba (m)', type: 'number', req: true }, { k: 'largura_m', label: 'Largura (m)', type: 'number', req: true },
      { k: 'alturas', label: 'Alturas medidas (m)', req: true, hide: true, dica: 'Como na ficha: três linhas com três pontos cada. Separe por ponto e vírgula; o sistema usa a média. Ex.: 1,20; 1,22; 1,18; 1,21; 1,20; 1,19' },
      { k: 'altura_m', label: 'Altura média (m)', type: 'number', ro: true }, { k: 'volume_m3', label: 'Volume (m³)', type: 'number', ro: true },
      { k: 'peso_bruto_t', label: 'Peso bruto na balança (t)', type: 'number', hide: true }, { k: 'tara_t', label: 'Tara (t)', type: 'number', hide: true },
      { k: 'densidade', label: 'Densidade real (t/m³)', ro: true, fmt: (_, r) => (r.peso_bruto_t && r.tara_t != null && r.volume_m3 ? num((r.peso_bruto_t - r.tara_t) / r.volume_m3, 3) : '—') },
      { k: 'placa_carreta', label: 'Placa da carreta', hide: true }, { k: 'motorista', label: 'Motorista', hide: true }, { k: 'obs', label: 'Observação', hide: true }, { k: 'por', label: 'Medido por', ro: true }]} />
    <p className="nota">Volume = comprimento × largura × altura média. A medição nova passa a valer na sua data: as viagens de antes continuam calculadas com a cubagem anterior.</p></>
}

export const TIPOS_CLIENTE = [{ v: 'federal', l: 'Órgão público federal' }, { v: 'estadual', l: 'Órgão público estadual' }, { v: 'municipal', l: 'Órgão público municipal' }, { v: 'concessionaria', l: 'Concessionária' }, { v: 'privado', l: 'Empresa privada' }]

export default function Cadastros() {
  const { eh, servicos, ccs, obras, obra, recarregarApp, regra } = useApp()
  const travaOn = regra('trava_cadastro_incompleto', true) !== false
  const [negN, setNegN] = useState(0)
  const { dados: emps } = useDados(() => sb.from('empresas_cnpj').select('id, razao, cnpj').eq('ativo', true).order('razao').then((r) => r.data || []), [])
  const [insumoHist, setInsumoHist] = useState('')
  // listas de apoio dos formulários: grupos de CC, grupos de reajuste em uso e quem pode ser engenheiro responsável
  const { dados: ap } = useDados(async () => { const [gcc, ind, perfis, insumos] = await Promise.all([q(sb.from('gcc').select('*').order('ordem')), q(sb.from('indices').select('grupo')),
    eh('diretor') ? q(sb.from('perfis').select('user_id, nome, perfil').in('perfil', ['engenheiro', 'diretor']).order('nome')) : [], q(sb.from('insumos').select('id, codigo, descricao').order('codigo'))]); return { gcc, grupos: [...new Set([...['pav', 'cap', 'emul', 'dren', 'sinh', 'sinv', 'incc', 'mob', 'adm'], ...ind.map((i) => i.grupo)])].sort(), perfis, insumos } }, [])
  const { dados: apF } = useDados(() => q(sb.from('fornecedores').select('id, razao').order('razao')), [])
  const { dados: apV } = useDados(async () => { const [veic, eqs] = await Promise.all([q(sb.from('veiculos_terceiros').select('id, placa, prefixo').order('placa')), eh('diretor', 'engenheiro', 'controller', 'adm_equip') ? q(sb.from('equipamentos').select('id, codigo, placa, tipo').order('codigo')) : []]); return { veic, eqs } }, [])
  const { dados: hist } = useDados(async () => (insumoHist ? q(sb.from('v_insumo_precos').select('*').eq('insumo_id', insumoHist).order('data', { ascending: false }).limit(200)) : []), [insumoHist])
  const optGrupo = (ap?.grupos || ['pav', 'cap', 'emul', 'dren', 'sinh', 'sinv', 'incc', 'mob', 'adm']).map((v) => ({ v, l: v }))
  const optCC = ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` }))
  const abas = [
    eh('diretor', 'financeiro') && ['empresa', 'Empresa'],
    eh('diretor') && ['obras', 'Obras'],
    obra && eh('diretor', 'engenheiro', 'controller') && ['trechos', 'Trechos da obra'],
    eh('diretor') && ['cnpj', 'Empresas e CNPJs'],
    eh('diretor', 'engenheiro', 'controller', 'adm') && ['neg', 'Negociações de preço'],
    ['servicos', 'Serviços'], ['ccs', 'Centros de custo'], eh('diretor') && ['gcc', 'Grupos (GCC)'], eh('diretor') && ['param', 'Parâmetros com vigência'], ['insumos', 'Insumos'], ['fornecedores', 'Fornecedores'],
    eh('diretor', 'engenheiro', 'dp') && ['funcoes', 'Funções'],
    eh('diretor', 'financeiro', 'engenheiro', 'controller') && ['indices', 'Índices de reajuste'],
    obra && eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip') && ['pend', 'Pendências'],
  ].filter(Boolean)
  // os primeiros passos mandam abrir direto numa aba
  const [aba, setAba] = useState(() => { const pedida = sessionStorage.getItem('ear-aba-cadastros'); sessionStorage.removeItem('ear-aba-cadastros'); return abas.some(([id]) => id === pedida) ? pedida : abas[0][0] })
  const dir = eh('diretor')

  return (
    <>
      <div className="abas">{abas.map(([id, n]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{n}</button>)}</div>
      {aba === 'pend' && <Pendencias />}
      {aba === 'empresa' && <><p className="nota">Dados da empresa que aparecem nos documentos e arquivos gerados. As contas bancárias ficam em Financeiro → Bancos e conciliação.</p>
        <Crud table="empresa" pk="id" titulo="Empresa" podeExcluir={false} podeCriar={false} cols={[
          { k: 'razao', label: 'Razão social', req: true }, { k: 'cnpj', label: 'CNPJ' },
          { k: 'regime_padrao', label: 'Regime tributário padrão', type: 'select', options: REGIMES },
          { k: 'email_equipamentos', label: 'E-mail do responsável de equipamentos (sede)', dica: 'Recebe o checklist de entrada e de saída dos equipamentos próprios.' }]} /></>}
      {aba === 'gcc' && <><p className="nota">Grupos em que os centros de custo são reunidos nos relatórios. Só o diretor altera.</p>
        <Crud table="gcc" pk="nome" titulo="Grupos de centros de custo (GCC)" order="ordem" podeExcluir={false} aoMudar={recarregarApp} cols={[{ k: 'nome', label: 'Grupo', req: true }, { k: 'ordem', label: 'Ordem nos relatórios', type: 'number', def: 0 }]} /></>}
      {aba === 'cnpj' && <><p className="nota">Empresas do grupo que faturam obras: matriz, filiais, consórcios e SPEs. A empresa de cada obra é escolhida no cadastro da obra.</p>
        <Crud table="empresas_cnpj" importavel={false} titulo="Empresas e CNPJs" order="razao" podeExcluir={false} cols={[
          { k: 'razao', label: 'Razão social', req: true }, { k: 'cnpj', label: 'CNPJ', req: true }, { k: 'tipo', label: 'Tipo', type: 'select', req: true, def: 'filial', options: [['matriz', 'Matriz'], ['filial', 'Filial'], ['consorcio', 'Consórcio'], ['spe', 'SPE']].map(([v, l]) => ({ v, l })) },
          { k: 'regime', label: 'Regime tributário', type: 'select', options: REGIMES }, { k: 'obs', label: 'Observação', hide: true }, { k: 'ativo', label: 'Ativa', type: 'bool', def: true }]} /></>}
      {aba === 'neg' && obra && <><p className="nota">Histórico das negociações de preço com fornecedores e subempreiteiros em {obra.codigo}. Para levar o preço novo a um recurso do planejamento ou da projeção em rascunho, use “Aplicar” no quadro abaixo; a regra da empresa define se antes é preciso a aprovação do diretor.</p>
        <Crud table="negociacoes_preco" importavel={false} titulo="Negociações de preço" filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} order="data" asc={false} podeEditar={eh('diretor', 'engenheiro')} cols={[
          { k: 'data', label: 'Data', type: 'date', req: true }, { k: 'descricao', label: 'Item negociado', req: true }, { k: 'unidade', label: 'Un.' },
          { k: 'preco_anterior', label: 'Preço anterior (R$)', type: 'number' }, { k: 'preco_negociado', label: 'Preço negociado (R$)', type: 'number', req: true }, { k: 'validade', label: 'Válido até', type: 'date' },
          { k: 'aplica', label: 'Onde se aplica', type: 'select', req: true, def: 'historico', options: [['historico', 'Só histórico'], ['planejamento', 'Planejamento'], ['projecao', 'Projeção']].map(([v, l]) => ({ v, l })) },
          { k: 'obs', label: 'Observação', hide: true }, { k: 'por', label: 'Registrado por', ro: true }, { k: 'aprovada_por', label: 'Aprovada por', ro: true }, { k: 'aplicada_onde', label: 'Aplicada em', ro: true }]} aoMudar={() => setNegN((x) => x + 1)} />
        <NegAcoes obra={obra} eh={eh} n={negN} /></>}
      {aba === 'obras' && <Crud table="obras" titulo="Obras" order="codigo" podeExcluir={false} aoMudar={recarregarApp} cols={[
        { k: 'codigo', label: 'Código', req: true }, { k: 'nome', label: 'Nome', req: true }, { k: 'rodovia', label: 'Rodovia', hide: true },
        { k: 'trecho', label: 'Trecho', hide: true }, { k: 'extensao_km', label: 'Extensão (km)', type: 'number', hide: true },
        { k: 'estaca_ini', label: 'Estaca inicial', type: 'number', hide: true }, { k: 'estaca_fim', label: 'Estaca final', type: 'number', hide: true },
        { k: 'estaca_m', label: 'Comprimento da estaca (m)', type: 'number', def: 20, req: true, hide: true, dica: 'Padrão: 20 m. Usado em todos os cálculos de extensão e de distância.' },
        { k: 'localiza_por', label: 'Lançamentos localizados por', type: 'select', def: 'estaca', req: true, hide: true, options: [{ v: 'estaca', l: 'Estaca' }, { v: 'km', l: 'Quilômetro' }], dica: 'Define o campo sugerido primeiro nos lançamentos. Os dois continuam aceitos.' },
        { k: 'municipio', label: 'Município(s)', hide: true }, { k: 'cliente', label: 'Cliente' }, { k: 'tipo_cliente', label: 'Tipo de cliente', type: 'select', hide: true, options: TIPOS_CLIENTE, dica: 'Usado para sugerir as retenções na fonte da nota de serviço (Impostos → Retenções na fonte).' }, { k: 'empresa_cnpj_id', label: 'Empresa que fatura (CNPJ)', type: 'select', hide: true, options: (emps || []).map((e) => ({ v: e.id, l: `${e.razao} · ${e.cnpj}` })), dica: 'Em branco = a empresa principal. Cadastre filiais, consórcios e SPEs em “Empresas e CNPJs”.' }, { k: 'contrato', label: 'Nº do contrato' }, { k: 'processo', label: 'Nº do processo', hide: true },
        { k: 'engenheiro_id', label: 'Engenheiro responsável', type: 'select', hide: true, options: (ap?.perfis || []).map((p) => ({ v: p.user_id, l: p.nome || p.user_id })) },
        { k: 'data_inicio', label: 'Início', type: 'date' }, { k: 'prazo_dias', label: 'Prazo (dias)', type: 'number', hide: true },
        { k: 'tipo', label: 'Tipo', type: 'select', def: 'obra', req: true, options: [{ v: 'obra', l: 'Obra' }, { v: 'projeto', l: 'Projeto' }] },
        { k: 'regime', label: 'Regime tributário', type: 'select', hide: true, options: REGIMES }, { k: 'iss_pct', label: 'ISSQN (%)', type: 'number', def: 0, hide: true }, { k: 'equip_dia_corte', label: 'Dia de corte da medição de equipamentos', type: 'number', def: 1, hide: true, dica: '1 = mês civil. Ex.: 21 = de 21 do mês anterior a 20 do mês.' },
        { k: 'desagio_pct', label: 'Deságio (%)', type: 'number', def: 0 },
        { k: 'desvio_pct', label: 'Desvio que exige justificativa (%)', type: 'number', def: 5, hide: true },
        { k: 'desvio_valor', label: 'Desvio que exige justificativa (R$)', type: 'money', def: 1000, hide: true },
        { k: 'consumo_desvio_pct', label: 'Desvio de consumo de diesel que acende o alerta (%)', type: 'number', def: 10, hide: true }, { k: 'medidor_salto_h', label: 'Salto máximo do horímetro num dia (h)', type: 'number', def: 24, hide: true }, { k: 'medidor_salto_km', label: 'Salto máximo do odômetro num dia (km)', type: 'number', def: 800, hide: true }, { k: 'chk_prazo_dias', label: 'Prazo para o dono responder o checklist (dias)', type: 'number', def: 5, hide: true, dica: 'Sem resposta nesse prazo, o checklist vale como validado.' },
        { k: 'data_base', label: 'Data-base do contrato (reajuste)', type: 'date', hide: true, dica: 'Mês do índice inicial. Em branco, a obra não reajusta.' },
        { k: 'reajuste_inicio', label: 'Reajustar medições a partir de', type: 'date', hide: true, dica: 'Em branco = desde a data-base. Use quando o reajuste só vale após o aniversário do contrato.' },
        { k: 'prazo_recebimento_dias', label: 'Prazo de recebimento do cliente (dias após a NF)', type: 'number', def: 30, hide: true },
        { k: 'caixa_fundo', label: 'Fundo fixo do caixa da obra (R$)', type: 'money', def: 0, hide: true },
        { k: 'situacao', label: 'Situação', type: 'select', def: 'ativa', req: true, options: ['ativa', 'paralisada', 'encerrada'].map((v) => ({ v, l: v })) },
      ]} />}
      {aba === 'obras' && obra && <Anexos tipo="obra_contrato" refId={obra.id} obraId={obra.id} titulo={'Documentos do contrato de ' + obra.codigo} podeAnexar={dir} podeRemover={dir} sugestao="Contrato assinado" />}
      {aba === 'trechos' && <><p className="nota">Trechos de {obra.codigo}{obra.estaca_ini != null && obra.estaca_fim != null ? `, da estaca ${num(obra.estaca_ini)} à ${num(obra.estaca_fim)}` : ''}. Cada estaca vale {num(obra.estaca_m || 20)} m. Os trechos aparecem nos lançamentos e nos relatórios de produção e de avanço físico. As estacas da obra e o comprimento da estaca ficam no cadastro da obra.</p>
        <Crud table="obra_trechos" importavel titulo={'Trechos de ' + obra.codigo} filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} order="estaca_ini" podeEditar={eh('diretor', 'engenheiro')} cols={[
          { k: 'nome', label: 'Trecho', req: true }, { k: 'estaca_ini', label: 'Estaca inicial', type: 'number' }, { k: 'estaca_fim', label: 'Estaca final', type: 'number' },
          { k: 'ext', label: 'Extensão (m)', ro: true, fmt: (_, r) => (r.estaca_ini != null && r.estaca_fim != null ? num((r.estaca_fim - r.estaca_ini) * (obra.estaca_m || 20)) : r.km_ini != null && r.km_fim != null ? num((r.km_fim - r.km_ini) * 1000) : '—') },
          { k: 'km_ini', label: 'Km inicial', type: 'number', hide: true, dica: 'Para obra localizada por quilômetro.' }, { k: 'km_fim', label: 'Km final', type: 'number', hide: true },
          { k: 'obs', label: 'Observação', hide: true }, { k: 'ativo', label: 'Ativo', type: 'bool', def: true }]} /></>}
      {aba === 'servicos' && <Crud table="servicos" importavel pk="codigo" titulo="Serviços (composições de custo)" order="ordem" podeEditar={dir} podeExcluir={false} aoMudar={recarregarApp} cols={[
        { k: 'codigo', label: 'Código', req: true }, { k: 'nome', label: 'Serviço', req: true }, { k: 'ordem', label: 'Ordem', type: 'number', def: 99 },
        { k: 'ativo', label: 'Ativo', type: 'bool', def: true },
      ]} />}
      {aba === 'servicos' && obra && <Crud table="obra_servicos" importavel={false} titulo={'Período previsto e dados de projeto de cada serviço em ' + obra.codigo} filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} order="inicio_previsto" podeEditar={eh('diretor', 'engenheiro')} vazio="Nenhum período informado. Sem ele, o início e o fim vêm do planejamento."
        cols={[{ k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) },
          { k: 'inicio_previsto', label: 'Início previsto', type: 'date' }, { k: 'fim_previsto', label: 'Fim previsto', type: 'date', dica: 'Comparado com a previsão de término em Relatórios e painéis.' },
          { k: 'espessura_proj_cm', label: 'Espessura de projeto (cm)', type: 'number', dica: 'Usada no previsto × realizado quando a ficha não traz a espessura de projeto.' }, { k: 'densidade', label: 'Densidade (t/m³)', type: 'number', hide: true, dica: 'Para serviço medido em toneladas: previsto = área × espessura × densidade.' },
          { k: 'largura_pista', label: 'Largura da pista (m)', type: 'number', hide: true, dica: 'Com ela, o avanço por estacas usa largura lançada ÷ largura da pista. Em branco: LD ou LE valem metade.' },
          { k: 'no_avanco', label: 'Aparece no avanço por estacas', type: 'bool', def: true, hide: true }, { k: 'obs', label: 'Observação' }]} />}
      {aba === 'servicos' && <><Crud table="servico_materiais" importavel={false} titulo="Materiais usados em cada serviço" order="servico" podeEditar={eh('diretor', 'engenheiro')} vazio="Nenhum material ligado a serviço."
        cols={[{ k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) },
          { k: 'insumo_id', label: 'Material', type: 'select', req: true, options: (ap?.insumos || []).map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao}` })), fmt: (v) => { const i = (ap?.insumos || []).find((x) => x.id === v); return i ? `${i.codigo} · ${i.descricao}` : '—' } },
          { k: 'obs', label: 'Observação' }]} />
        <p className="nota">Serviço com materiais ligados mostra só esses materiais nos lançamentos de produção e nas fichas. Serviço sem nenhum material ligado mostra a lista inteira.</p></>}
      {aba === 'ccs' && <>
        <p className="nota">Numeração CC0001 a CC0048 na ordem do planejamento. O grupo (GCC) de cada linha é uma sugestão inicial e deve ser confirmado pelo diretor.</p>
        <Crud table="centros_custo" importavel pk="codigo" titulo="Centros de custo" order="ordem" podeEditar={dir} podeExcluir={false} aoMudar={recarregarApp} cols={[
          { k: 'codigo', label: 'Código', req: true }, { k: 'ordem', label: 'Ordem', type: 'number', req: true }, { k: 'nome', label: 'Linha de custo', req: true },
          { k: 'tipo', label: 'Tipo', type: 'select', req: true, options: [{ v: 'indireto', l: 'Indireto' }, { v: 'direto', l: 'Direto' }] },
          { k: 'gcc', label: 'Grupo (GCC)', type: 'select', options: (ap?.gcc || []).map((g) => ({ v: g.nome, l: g.nome })) },
        ]} /></>}
      {aba === 'insumos' && <Crud table="insumos" importavel titulo="Insumos" order="codigo" podeEditar={eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip')} cols={[
        { k: 'codigo', label: 'Código', req: true }, { k: 'descricao', label: 'Descrição', req: true }, { k: 'unidade', label: 'Unidade', req: true },
        { k: 'cc', label: 'CC padrão', type: 'select', options: optCC }, { k: 'grupo_reajuste', label: 'Grupo de reajuste', type: 'select', options: optGrupo, hide: true }, { k: 'estoque', label: 'Controla estoque físico', type: 'bool' }, { k: 'combustivel', label: 'É combustível (diesel)', type: 'bool', hide: true, dica: 'As compras deste insumo dão o preço médio do litro usado no custo de diesel por equipamento.' },
        { k: 'unidade_consumo', label: 'Unidade de consumo', hide: true, dica: 'Se diferente da unidade de compra (ex.: compra em m³, consome em t).' }, { k: 'fator_conversao', label: 'Fator de conversão (compra → consumo)', type: 'number', def: 1, hide: true, dica: 'Ex.: densidade para converter m³ em tonelada.' },
      ]} />}
      {aba === 'insumos' && <section className="bloco"><div className="bloco-topo"><h3>Histórico de preços praticados</h3>
        <select value={insumoHist} onChange={(e) => setInsumoHist(e.target.value)} aria-label="Insumo do histórico"><option value="">Escolha o insumo…</option>{(ap?.insumos || []).map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></div>
        <p className="nota">Vem das compras aprovadas das obras a que você tem acesso; nada é digitado aqui. Serve de referência para o planejamento e a projeção.</p>
        {insumoHist && <div className="rolagem"><table><thead><tr><th>Data</th><th>Obra</th><th>Fornecedor</th><th>Documento</th><th className="dir">Quantidade</th><th className="dir">Preço unitário</th></tr></thead>
          <tbody>{(hist || []).map((h, i) => <tr key={i}><td>{dataBR(h.data)}</td><td>{obras.find((o) => o.id === h.obra_id)?.codigo || '—'}</td><td>{h.fornecedor}</td><td>{h.documento}</td><td className="dir">{num(h.quantidade, 4)} {h.unidade}</td><td className="dir">{brl(h.valor_unit)}</td></tr>)}
            {hist && !hist.length && <tr><td colSpan="6" className="vazio">Nenhuma compra aprovada deste insumo ainda.</td></tr>}
            {hist && hist.length > 0 && <tr className="total"><td colSpan="5">Preço médio ponderado · última compra</td><td className="dir">{brl(hist.reduce((a, h) => a + h.quantidade * h.valor_unit, 0) / hist.reduce((a, h) => a + Number(h.quantidade), 0))} · {brl(hist[0].valor_unit)}</td></tr>}</tbody></table></div>}
      </section>}
      {aba === 'fornecedores' && <Crud table="fornecedores" importavel titulo="Fornecedores e terceiros" order="razao" podeEditar={!eh('dp')} cols={[
        { k: 'razao', label: 'Razão social', req: true }, { k: 'cnpj', label: travaOn ? 'CNPJ / CPF *' : 'CNPJ / CPF', dica: 'Obrigatório em fornecedor novo; sem ele, o fornecedor não entra em compra nem em contrato (Regras da empresa → Travas de cadastro).' },
        { k: 'tipo', label: 'Tipo', type: 'select', options: ['Fornecedor de material', 'Locador de equipamento', 'Transportador / carreteiro', 'Subempreiteiro', 'Prestador de serviço'].map((v) => ({ v, l: v })) },
        { k: 'prazo_dias', label: 'Prazo padrão (dias)', type: 'number' },
        { k: 'cubagem_m3', label: 'Carreteiro: cubagem do caminhão (m³)', type: 'number', hide: true }, { k: 'preco_km', label: 'Carreteiro: preço por unidade × km (R$)', type: 'number', hide: true, dica: 'Usado na medição do transportador.' },
        { k: 'preco_km_unidade', label: 'Carreteiro: unidade do preço', type: 'select', hide: true, options: ['t·km', 'm³·km'].map((v) => ({ v, l: v })) },
        { k: 'banco_codigo', label: 'Código do banco (3 dígitos)', hide: true, dica: 'Para o arquivo de pagamento ao banco. Ex.: 001, 237, 341.' }, { k: 'agencia', label: 'Agência (sem dígito)', hide: true }, { k: 'conta', label: 'Conta (sem dígito)', hide: true }, { k: 'conta_dv', label: 'Dígito da conta', hide: true },
        { k: 'pix_tipo', label: 'Tipo de chave PIX', type: 'select', hide: true, options: [{ v: 'cpf_cnpj', l: 'CPF / CNPJ (o do cadastro)' }, { v: 'telefone', l: 'Telefone' }, { v: 'email', l: 'E-mail' }, { v: 'aleatoria', l: 'Chave aleatória' }], dica: 'Com chave PIX, o arquivo de pagamento usa PIX em vez de TED.' },
        { k: 'pix_chave', label: 'Chave PIX', hide: true, dica: 'Deixe em branco quando a chave é o próprio CPF/CNPJ.' },
      ]} />}
      {aba === 'fornecedores' && obra && eh('diretor', 'engenheiro', 'controller', 'adm', 'financeiro') && <><Crud table="fornecedor_materiais" importavel={false} titulo={'Materiais por fornecedor em ' + obra.codigo + ': preço e distância até o trecho'} filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} order="vigencia_ini" asc={false} podeEditar={eh('diretor', 'engenheiro', 'controller')}
        vazio="Nenhum material por fornecedor nesta obra." cols={[
          { k: 'fornecedor_id', label: 'Fornecedor', type: 'select', req: true, options: (apF || []).map((f) => ({ v: f.id, l: f.razao })), fmt: (v) => (apF || []).find((f) => f.id === v)?.razao || '—' },
          { k: 'insumo_id', label: 'Material', type: 'select', req: true, options: (ap?.insumos || []).map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao}` })), fmt: (v) => (ap?.insumos || []).find((x) => x.id === v)?.descricao || '—' },
          { k: 'preco', label: 'Preço do material (R$ por unidade)', type: 'number' },
          { k: 'distancia_km', label: 'Distância do fornecedor até o trecho (km)', type: 'number', req: true, def: 0, dica: 'Do fornecedor até o ponto em que o caminhão entra no trecho.' },
          { k: 'estaca_acesso', label: 'Estaca de entrada no trecho', type: 'number', dica: 'A distância de cada viagem soma o percurso dessa estaca até a de descarga.' },
          { k: 'preco_km', label: 'Transporte contratado: R$ por unidade × km', type: 'number', hide: true, dica: 'Em branco quando o transporte é do próprio fornecedor.' },
          { k: 'vigencia_ini', label: 'Vale a partir de', type: 'date', req: true }, { k: 'obs', label: 'Observação', hide: true }]} />
        <p className="nota">Preço ou distância novos entram em uma linha nova, com a data em que passam a valer; a linha anterior continua valendo para os lançamentos de antes.</p></>}
      {aba === 'fornecedores' && <VeiculosTerceiros edita={eh('diretor', 'engenheiro', 'controller', 'adm_equip')} />}
      {aba === 'fornecedores' && !eh('dp') && <Cubagens edita={eh('diretor', 'engenheiro', 'controller', 'adm_equip')} veiculos={apV?.veic} equipamentos={apV?.eqs} />}
      {aba === 'param' && <><p className="nota">Percentuais e parâmetros que mudam com o tempo. Cada linha vale a partir da sua data; a anterior é encerrada, nunca alterada, para não mexer em meses fechados. Sem linha vigente, vale o valor do planejamento aprovado do ano. A obra em branco vale para todas.</p>
        <Crud table="parametros_vigencia" titulo="Parâmetros com vigência" order="vigencia_ini" asc={false} podeEditar={eh('diretor')} cols={[
          { k: 'chave', label: 'Parâmetro', type: 'select', req: true, options: [['leis_sociais_pct', 'Leis sociais (% sobre salário e horas extras)'], ['lubrificante_pct', 'Lubrificante (% do diesel)'], ['densidade_cbuq', 'Densidade do CBUQ (t/m³)']].map(([v, l]) => ({ v, l })), fmt: (v) => ({ leis_sociais_pct: 'Leis sociais (%)', lubrificante_pct: 'Lubrificante (%)', densidade_cbuq: 'Densidade do CBUQ' }[v] || v) },
          { k: 'obra_id', label: 'Obra', type: 'select', options: obras.map((o) => ({ v: o.id, l: o.codigo })), fmt: (v) => obras.find((o) => o.id === v)?.codigo || 'todas' },
          { k: 'valor', label: 'Valor', type: 'number', req: true }, { k: 'vigencia_ini', label: 'Vale a partir de', type: 'date', req: true }, { k: 'vigencia_fim', label: 'Até', type: 'date', fmt: (v) => (v ? dataBR(v) : 'em vigor') }]} /></>}
      {aba === 'indices' && <Indices />}
      {aba === 'funcoes' && <Crud table="funcoes" importavel titulo="Funções e salário de referência" order="nome" podeEditar={eh('diretor', 'dp')} cols={[
        { k: 'nome', label: 'Função', req: true }, { k: 'salario_ref', label: 'Salário base de referência', type: 'money' },
        { k: 'tipo', label: 'Tipo', type: 'select', def: 'direto', req: true, options: [{ v: 'direto', l: 'Direto' }, { v: 'indireto', l: 'Indireto' }] },
        { k: 'cbo', label: 'CBO', hide: true, dica: 'Código da ocupação (6 dígitos), usado no rascunho de admissão para o eSocial.' },
        { k: 'exige_cnh', label: 'Exige CNH', type: 'bool', dica: 'Motorista e operador: a CNH do checklist admissional não pode ser "não se aplica".' },
      ]} />}
    </>
  )
}

// negociações ainda não aplicadas: aprovação do diretor e aplicação do preço a um recurso do plano ou da projeção em rascunho
function NegAcoes({ obra, eh, n }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.from('negociacoes_preco').select('*').eq('obra_id', obra.id).is('aplicada_em', null).neq('aplica', 'historico').order('data', { ascending: false })), [obra.id, n])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.length) return null
  const aprovar = (x) => tentar(() => q(sb.rpc('negociacao_aprovar', { p_id: x.id })), recarregar, 'Negociação aprovada.')
  const aplicar = (x) => tentar(async () => {
    const recs = x.aplica === 'planejamento'
      ? (await todos(() => sb.from('plan_recursos').select('id, descricao, preco, plan_servicos!inner(servico, planejamentos!inner(obra_id, status, ano, versao))').eq('plan_servicos.planejamentos.obra_id', obra.id).eq('plan_servicos.planejamentos.status', 'rascunho').order('id'))).map((r) => ({ v: r.id, l: `${r.plan_servicos.planejamentos.ano} v${r.plan_servicos.planejamentos.versao} · ${r.plan_servicos.servico} · ${r.descricao} (${brl(r.preco)})` }))
      : (await todos(() => sb.from('projecao_recursos').select('id, descricao, preco, projecao_servicos!inner(servico, projecoes!inner(obra_id, status, ano, numero))').eq('projecao_servicos.projecoes.obra_id', obra.id).eq('projecao_servicos.projecoes.status', 'rascunho').order('id'))).map((r) => ({ v: r.id, l: `Projeção ${r.projecao_servicos.projecoes.numero} · ${r.projecao_servicos.servico} · ${r.descricao} (${brl(r.preco)})` }))
    if (!recs.length) throw new Error(x.aplica === 'planejamento' ? 'Não há planejamento em rascunho nesta obra. O plano aprovado é congelado: crie uma nova versão para aplicar o preço.' : 'Não há projeção em rascunho com a cópia do plano nesta obra.')
    const r = await perguntar('Aplicar o preço negociado', [{ k: 'rec', label: 'Recurso que recebe o preço de ' + brl(x.preco_negociado), req: true, options: recs.sort((a, b) => a.l.localeCompare(b.l)) }], { msg: `“${x.descricao}”. O preço do recurso escolhido passa a ser o negociado, e a negociação guarda onde foi aplicada.`, ok: 'Aplicar' }); if (!r) return
    const onde = await q(sb.rpc('negociacao_aplicar', { p_id: x.id, p_recurso: r.rec })); avisar('Preço aplicado em ' + onde + '.', 'ok') }, recarregar)
  return (<><h4 style={{ margin: '14px 0 6px' }}>Negociações a aplicar</h4>
    <table><thead><tr><th>Data</th><th>Item</th><th className="dir">Preço negociado</th><th>Aplica em</th><th>Aprovação</th><th /></tr></thead>
      <tbody>{dados.map((x) => <tr key={x.id}><td>{dataBR(x.data)}</td><td>{x.descricao}</td><td className="dir">{brl(x.preco_negociado)}</td><td>{x.aplica === 'planejamento' ? 'Planejamento' : 'Projeção'}</td>
        <td>{x.aprovada_em ? `${x.aprovada_por} · ${dataBR(x.aprovada_em.slice(0, 10))}` : '—'}</td>
        <td className="acoes">{!x.aprovada_em && eh('diretor') && <button data-grava className="link" onClick={() => aprovar(x)}>Aprovar</button>}{eh('diretor', 'engenheiro') && <button data-grava className="link" onClick={() => aplicar(x)}>Aplicar…</button>}</td></tr>)}</tbody></table></>)
}
