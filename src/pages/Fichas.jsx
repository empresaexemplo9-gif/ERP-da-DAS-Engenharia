import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, Carregando, Selo, num, brl, dataBR, hojeISO, soma, tentar, avisar, confirmar, perguntar, fimDoMes } from '../lib/util'
import { useApp } from '../App'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'
import { LeituraIA, aplicarLeitura } from '../lib/LeituraIA'
import { abasDe, abaValida, ligada } from '../lib/ferramentas'

const n = (v) => { const x = Number(String(v ?? '').replace(',', '.')); return Number.isFinite(x) ? x : 0 }
// comprimento da estaca da obra (padrão 20 m); definido pela tela ao abrir, a partir do cadastro da obra
let EST_M = 20
// obra localizada por quilômetro (Cadastros → Obras): as fichas recebem km no lugar da estaca e gravam o trecho convertido em estacas
let KM = false
export const defEstaca = (m, por) => { EST_M = Number(m) > 0 ? Number(m) : 20; KM = por === 'km' }
const passo = () => (KM ? 1000 : EST_M)                                          // metros por unidade digitada: 1 estaca = 20 m, 1 km = 1000 m
export const rotulo = (t) => (KM ? String(t).replace(/Estaca/g, 'Km').replace(/estaca/g, 'km') : t)
const emEstaca = (v) => (v == null || v === '' ? v : KM ? Math.round(Number(v) * 1000 / EST_M * 10000) / 10000 : v)   // do que foi digitado para estaca
const daEstaca = (v) => (v == null || v === '' ? v : KM ? Math.round(Number(v) * EST_M / 1000 * 10000) / 10000 : v)   // da estaca do cadastro para o que a ficha mostra
// posição em metros: estaca (ou km) mais a fração em metros, quando a ficha tem a coluna
const pos = (e, fr) => n(e) * passo() + n(fr)
const ext = (l) => Math.abs(pos(l.estaca_fim, l.fr_fim) - pos(l.estaca_ini, l.fr_ini))   // o trecho pode ser digitado em estaca decrescente
// espessura anotada em metros no papel (0,05) vale como centímetros (5): abaixo de 1 é metro
const espCm = (v) => (n(v) > 0 && n(v) < 1 ? n(v) * 100 : n(v))
const avisoEsp = (ls) => ls.map((l, i) => (n(l.espessura) > 0 && n(l.espessura) < 1 ? `Linha ${i + 1}: espessura ${num(n(l.espessura), 3)} lida como metros (${num(n(l.espessura) * 100, 1)} cm).` : null)).filter(Boolean)
const unNorm = (u) => String(u || '').toLowerCase().replace(/²/g, '2').replace(/³/g, '3').replace(/[^a-z0-9]/g, '')
const horas = (a, b) => { if (!a || !b) return 0; const [h1, m1] = a.split(':').map(Number), [h2, m2] = b.split(':').map(Number); let d = h2 * 60 + m2 - h1 * 60 - m1; if (d < 0) d += 1440; return d / 60 }
const E = [{ k: 'estaca_ini', l: 'Estaca inicial', t: 'n' }, { k: 'estaca_fim', l: 'Estaca final', t: 'n' }]
const LADO = ['LD', 'LE', 'Eixo']
const nn = (v) => (v === '' || v == null ? null : n(v))
const espAp = (l, c) => (ext(l) * n(l.largura) && n(c.densidade) ? n(l.peso) / (ext(l) * n(l.largura)) / n(c.densidade) * 100 : 0)   // espessura (cm) pela tonelagem, área e densidade
let TOL_LIG = 10   // tolerância da taxa de ligante e agregado, em % (Regras)
export const defTolLig = (p) => { TOL_LIG = Number(p) > 0 ? Number(p) : 10 }
const fora10 = (x, p) => !!(n(p) && x && Math.abs(x - n(p)) / n(p) * 100 > TOL_LIG)
// ligante da linha, em litros: o medido ou área × taxa informada (taxa em kg/m² é convertida pela densidade do ligante)
const ligL = (l, c) => n(l.litros) || ext(l) * n(l.largura) * n(l.taxa) / (c?.taxa_un === 'kg/m²' ? n(c.dens_lig) || 1 : 1)
// distância de cada viagem: a DMT informada ou a diferença de estacas (origem da linha ou do cabeçalho) mais o afastamento; viagem sem estaca usa a média das outras; nunca menos que o DT mínimo
const distV = (c, ls) => { const tem = (x) => x !== '' && x != null; const org = (l) => (tem(l.origem) ? l.origem : c.estaca_origem)
  const propria = (l) => (tem(l.estaca) && tem(org(l)) ? Math.abs(n(l.estaca) - n(org(l))) * passo() / 1000 + n(c.afast) / 1000 : null)
  const ds = ls.map(propria).filter((x) => x != null); const media = ds.length ? soma(ds, (x) => x) / ds.length : 0
  return (l) => Math.max(n(c.dmt) || (propria(l) ?? media), n(c.dt_min)) }
const temV = (x) => x !== '' && x != null
const distAp = (l, c) => (temV(c.usina_estaca) && temV(l.estaca_ini) ? n(c.dist_fixa) + Math.abs(meio(l.estaca_ini, l.estaca_fim) - n(c.usina_estaca)) * passo() / 1000 + n(c.usina_afast) / 1000 : 0)
const meio = (a, b) => (b === '' || b == null ? n(a) : (n(a) + n(b)) / 2)
const dmtBD = (l, c) => (l.o_ini !== '' && l.o_ini != null && l.d_ini !== '' && l.d_ini != null ? Math.max(Math.abs(meio(l.d_ini, l.d_fim) - meio(l.o_ini, l.o_fim)) * passo() / 1000 + n(l.afast) / 1000, n(c.dt_min)) : 0)
// trecho de cada linha da ficha, gravado na produção ao conferir (estacas, lado, largura, espessura em metros e quantidade)
const trechosDe = (T, c, ls) => ls.map((l) => (T.trecho ? T.trecho(l, c) : l.estaca_ini !== '' && l.estaca_ini != null ? { lado: l.lado || c.lado || '', estaca_ini: n(l.estaca_ini), estaca_fim: nn(l.estaca_fim) ?? n(l.estaca_ini), largura: nn(l.largura), espessura: T.espM ? T.espM(l, c) : null, quantidade: T.ql ? Math.round(T.ql(l, c) * 10000) / 10000 : null } : null)).filter(Boolean).map((t) => ({ ...t, estaca_ini: emEstaca(t.estaca_ini), estaca_fim: emEstaca(t.estaca_fim) }))

const pesoAp = (l) => n(l.bruto) - n(l.tara) - n(l.retorno)   // pesagem: o que ficou no trecho
// TSD: brita e emulsão de cada linha: o que foi pesado ou medido ou, em branco, a taxa anotada × a área do trecho
const tsdB = (l) => { const a = ext(l) * n(l.largura); return (n(l.b1) || n(l.tb1) * a) + (n(l.b0) || n(l.tb0) * a) }
const tsdE = (l, c) => { const a = ext(l) * n(l.largura), d = n(c?.dens_emulsao) || 1; return (n(l.e1) || n(l.te1) * a / d) + (n(l.e2) || n(l.te2) * a / d) + (n(l.e3) || n(l.te3) * a / d) }
// Cada tipo: campos do cabeçalho, campos da linha (na ordem do papel), colunas calculadas por linha e o resumo da ficha.
// "qtd" é o que vai para a produção ao conferir (null = ficha só de controle).
// viagens do trecho de BGS: o número informado ou, em branco, a contagem dos horários anotados
const vg = (l) => n(l.viagens) || (String(l.horarios || '').match(/\d{1,2}[:h]\d{2}/g) || []).length
export const TIPOS = {
  viagens: { nome: 'Viagens de caminhão (terraplenagem, cascalho, BGS)', linhasPapel: 21, assin: ['Rubrica na saída', 'Rubrica na chegada'],
    cab: [{ k: 'local', l: 'Local / trecho' }, { k: 'lado', l: 'Lado' }, { k: 'carga', l: 'Equipamento de carga (escavadeira)' }, { k: 'h_carga', l: 'Horas do equipamento de carga', t: 'n' }, { k: 'destino', l: 'Jazida / cascalheira / destino' }, { k: 'material', l: 'Material' }, { k: 'placa', l: 'Placa / prefixo' }, { k: 'contratada', l: 'Contratada' }, { k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }, { k: 'h_trab', l: 'Horas trabalhadas do caminhão (pagamento por hora)', t: 'n' }, { k: 'estaca_origem', l: 'Estaca da jazida / origem', t: 'n' }, { k: 'afast', l: 'Afastamento da origem até a pista (m)', t: 'n', d: 'Soma na distância de cada viagem. Vem do cadastro do depósito quando a origem é escolhida.' }, { k: 'dmt', l: 'DMT informada (km)', t: 'n', d: 'Em branco: calcula pela estaca de origem e de descarga, mais o afastamento.' }, { k: 'dt_min', l: 'DT mínimo (km)', t: 'n' }],
    lin: [{ k: 'saida', l: 'Saída', t: 'h' }, { k: 'chegada', l: 'Chegada', t: 'h' }, { k: 'material', l: 'Material' }, { k: 'origem', l: 'Origem (estaca)', t: 'n' }, { k: 'estaca', l: 'Descarga (estaca)', t: 'n' }, { k: 'obs', l: 'Observação' }],
    trecho: (l, c) => (l.estaca !== '' && l.estaca != null ? { lado: c.lado || '', estaca_ini: n(l.estaca), estaca_fim: n(l.estaca), quantidade: n(c.capacidade) || null } : null),
    lc: [['Distância (km)', (l, _i, ls, c) => distV(c, ls)(l)], ['Momento (m³·km)', (l, _i, ls, c) => n(c.capacidade) * distV(c, ls)(l)],
      ['Valor da viagem (R$)', (l, _i, ls, c, ctx) => (ctx.preco.modalidade === 'viagem' ? Number(ctx.preco.preco) : n(c.capacidade) * distV(c, ls)(l) * Number(ctx.preco.preco)), null, (ctx) => ctx.preco && Number(ctx.preco.preco) > 0 && ['momento', 'viagem'].includes(ctx.preco.modalidade), 2]],
    calc: (c, ls) => { const v = ls.length, vol = v * n(c.capacidade); const d = distV(c, ls)
      const dmt = v ? soma(ls, d) / v : Math.max(n(c.dmt), n(c.dt_min))   // média das distâncias das viagens, cada uma já com o DT mínimo
      return { res: [['Viagens', v, ''], ['Volume (viagens × capacidade)', vol, 'm³'], ['DMT', dmt, 'km'], ['Momento de transporte', vol * dmt, 'm³·km'], ...(n(c.h_carga) ? [['Produção do equipamento de carga', vol / n(c.h_carga), 'm³/h']] : [])], qtd: vol, un: 'm³', momento: vol * dmt } } },
  usina: { nome: 'Usina: tickets de pesagem de massa', linhasPapel: 25,
    cab: [{ k: 'faixa', l: 'Faixa do CBUQ' }, { k: 'cap', l: 'CAP consumido no dia (t)', t: 'n' }, { k: 'teor_projeto', l: 'Teor de CAP de projeto (%)', t: 'n' }, { k: 'agregados', l: 'Agregados consumidos (t)', t: 'n' }, { k: 'oleo', l: 'Óleo de queima (L)', t: 'n' }, { k: 'rejeito', l: 'Rejeito (t)', t: 'n' }, { k: 'dmt', l: 'Distância usina → aplicação (km)', t: 'n', d: 'Para o momento de transporte da massa (t·km) dos caminhões de terceiros.' }],
    lin: [{ k: 'ticket', l: 'Nº do ticket' }, { k: 'placa', l: 'Placa' }, { k: 'transportador', l: 'Transportador' }, { k: 'motorista', l: 'Motorista' }, { k: 'faixa', l: 'Faixa' }, { k: 'hora', l: 'Hora de saída', t: 'h' }, { k: 'bruto', l: 'Bruto (t)', t: 'n' }, { k: 'tara', l: 'Tara (t)', t: 'n' }, { k: 'temp', l: 'Temperatura (°C)', t: 'n' }, { k: 'chegada', l: 'Chegada no trecho', t: 'h' }, { k: 'local', l: 'Local de descarga' }, { k: 'obs', l: 'Observação' }],
    lc: [['Líquido (t)', (l) => n(l.bruto) - n(l.tara)], ['Acumulado (t)', (l, i, ls) => soma(ls.slice(0, i + 1), (x) => n(x.bruto) - n(x.tara))]],
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.bruto) - n(l.tara)); const usinado = t + n(c.rejeito); const teor = usinado && n(c.cap) ? n(c.cap) / usinado * 100 : 0
      return { mat: [['CAP', n(c.cap), 't'], ['Agregados', n(c.agregados), 't'], ['Óleo de queima', n(c.oleo), 'L']], res: [['Tickets', ls.length, ''], ['Toneladas produzidas no dia', t, 't'], ...(() => { const g = {}; for (const l of ls) { const f = String(l.faixa || c.faixa || '').trim(); if (f) g[f] = (g[f] || 0) + n(l.bruto) - n(l.tara) } return Object.keys(g).length > 1 ? Object.entries(g).map(([f, v]) => ['Faixa ' + f, v, 't']) : [] })(), ...(n(c.rejeito) ? [['Rejeito', n(c.rejeito), 't']] : []), ...(teor ? [['Teor de CAP real', teor, '%']] : []), ...(n(c.oleo) && usinado ? [['Óleo de queima', n(c.oleo) / usinado, 'L/t']] : []), ...(n(c.dmt) ? [['Momento de transporte da massa', t * n(c.dmt), 't·km']] : [])], qtd: t, un: 't',
        alerta: (() => { const fx = String(c.faixa || '').toUpperCase().replace(/FAIXA/g, '').trim(); const tp = fx === 'B' && n(c.teor_b) ? n(c.teor_b) : fx === 'C' && n(c.teor_c) ? n(c.teor_c) : n(c.teor_projeto)   // teor de projeto da faixa (parâmetro do plano), quando houver
          return teor && tp && Math.abs(teor - tp) > 0.3 ? `Teor de CAP de ${num(teor)}% fora do projeto${tp !== n(c.teor_projeto) ? ` da faixa ${fx}` : ''} (${num(tp)}% ± 0,3).` : null })() } } },
  aplicacao: { nome: 'Aplicação de CBUQ', linhasPapel: 20,
    cab: [{ k: 'material', l: 'Material / faixa' }, { k: 'densidade', l: 'Densidade (t/m³)', t: 'n', def: 2.375, d: 'Escolhendo a usina, vem a densidade do traço cadastrado nela.' }, { k: 'esp_projeto', l: 'Espessura de projeto (cm)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (cm)', t: 'n', def: 0.5 },
      { k: 'pintura_taxa', l: 'Pintura de ligação: taxa do laboratório (L/m²)', t: 'n', d: 'Com a taxa e o serviço da pintura escolhido, a pintura é lançada junto ao conferir: área × taxa.' },
      { k: 'usina_estaca', l: 'Estaca de acesso da usina', t: 'n', d: 'Vem do cadastro da usina. Com ela, a ficha calcula a distância e o momento de transporte de cada carga.' }, { k: 'usina_afast', l: 'Afastamento da usina até a pista (m)', t: 'n' },
      { k: 'dist_fixa', l: 'Distância fixa até o trecho (km)', t: 'n', d: 'Opcional: percurso fora do trecho, somado em todas as cargas.' }],
    lin: [{ k: 'ticket', l: 'Ticket' }, { k: 'placa', l: 'Placa' }, { k: 'motorista', l: 'Motorista' }, { k: 'peso', l: 'Peso (t)', t: 'n' }, ...E, { k: 'lado', l: 'Lado', op: LADO }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'esp_medida', l: 'Espessura medida (cm)', t: 'n' }, { k: 'temp', l: 'Temperatura na descarga (°C)', t: 'n' }, { k: 'km', l: 'Km' }, { k: 'obs', l: 'Observação' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Espessura (cm)', (l, _i, _ls, c) => espAp(l, c), (l, _i, _ls, c) => n(c.esp_projeto) > 0 && espAp(l, c) > 0 && Math.abs(espAp(l, c) - n(c.esp_projeto)) > n(c.tolerancia)],
      ['Previsto (t)', (l, _i, _ls, c) => ext(l) * n(l.largura) * n(c.esp_projeto) / 100 * n(c.densidade)],
      ['Aplicado − previsto (t)', (l, _i, _ls, c) => (n(c.esp_projeto) > 0 && ext(l) * n(l.largura) ? n(l.peso) - ext(l) * n(l.largura) * n(c.esp_projeto) / 100 * n(c.densidade) : 0), (l, _i, _ls, c) => n(c.esp_projeto) > 0 && espAp(l, c) > 0 && Math.abs(espAp(l, c) - n(c.esp_projeto)) > n(c.tolerancia)],
      ['Distância (km)', (l, _i, _ls, c) => distAp(l, c), null, (_ctx, c) => temV(c.usina_estaca)], ['Momento (t·km)', (l, _i, _ls, c) => n(l.peso) * distAp(l, c), null, (_ctx, c) => temV(c.usina_estaca), 2]],
    // a distância de cada carga fica gravada na linha: é ela que paga o transporte da massa do ticket (Terceiros → carreteiros)
    grava: (l, c) => { const d = distAp(l, c); const r = { ...l }; delete r.dist_km; if (d > 0) r.dist_km = Math.round(d * 1000) / 1000; return r },
    trecho: (l, c) => (l.estaca_ini !== '' && l.estaca_ini != null ? { lado: l.lado || '', estaca_ini: n(l.estaca_ini), estaca_fim: nn(l.estaca_fim) ?? n(l.estaca_ini), largura: nn(l.largura), espessura: espAp(l, c) ? Math.round(espAp(l, c) * 100) / 10000 : null, quantidade: nn(l.peso), ticket: l.ticket || '', placa: l.placa || '' } : null),
    // a mesma viagem pode ter mais de um ponto de aplicação: a soma das linhas de cada ticket tem de fechar com a pesagem da usina
    conf: (c, ls, ctx) => { const g = {}; for (const l of ls) { const t = String(l.ticket || '').trim(); if (t) { g[t] = g[t] || { peso: 0, n: 0 }; g[t].peso += n(l.peso); g[t].n++ } }
      const av = []; const us = ctx.tickets || []
      for (const [t, x] of Object.entries(g)) { const u = us.find((y) => y.ticket === t); if (u && Math.abs(x.peso - Number(u.liquido)) > 0.05) av.push(`Ticket ${t}: ${num(x.peso, 2)} t aplicadas em ${x.n} ponto(s), ${num(u.liquido, 2)} t pesadas na usina (diferença de ${num(x.peso - Number(u.liquido), 2)} t).`)
        else if (!u && us.length) av.push(`Ticket ${t} não está na ficha da usina deste dia.`) }
      const usados = new Set(Object.keys(g)); const faltam = us.filter((u) => !usados.has(u.ticket)); if (ls.length && faltam.length) av.push(`${faltam.length} ticket(s) da usina sem aplicação lançada: ${faltam.slice(0, 8).map((u) => u.ticket).join(', ')}${faltam.length > 8 ? '…' : ''}.`)
      for (const [i, l] of ls.entries()) if (n(l.esp_medida) > 0 && n(c.esp_projeto) > 0 && Math.abs(n(l.esp_medida) - n(c.esp_projeto)) > n(c.tolerancia)) av.push(`Linha ${i + 1}: espessura medida de ${num(l.esp_medida)} cm fora da tolerância (projeto ${num(c.esp_projeto)} ± ${num(c.tolerancia)} cm).`)
      return av },
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.peso)), a = soma(ls, (l) => ext(l) * n(l.largura)); const esp = a && n(c.densidade) ? t / a / n(c.densidade) * 100 : 0; const fora = n(c.esp_projeto) && esp && Math.abs(esp - n(c.esp_projeto)) > n(c.tolerancia)
      const prev = a * n(c.esp_projeto) / 100 * n(c.densidade); const lt = a * n(c.pintura_taxa); const mom = soma(ls, (l) => n(l.peso) * distAp(l, c)), tm = soma(ls.filter((l) => distAp(l, c) > 0), (l) => n(l.peso))
      return { momento: mom || undefined, res: [['Toneladas aplicadas', t, 't'], ['Área aplicada', a, 'm²'], ...(mom ? [['Distância média das cargas', tm ? mom / tm : 0, 'km'], ['Momento de transporte da massa', mom, 't·km']] : []), ...(prev ? [['Toneladas previstas (área × espessura × densidade)', prev, 't'], ['Aplicado − previsto', t - prev, 't']] : []), ...(n(c.densidade) ? [['Volume aplicado (toneladas ÷ densidade)', t / n(c.densidade), 'm³']] : []), ...(prev ? [['Volume previsto (área × espessura)', a * n(c.esp_projeto) / 100, 'm³']] : []), ['Taxa de aplicação', a ? t * 1000 / a : 0, 'kg/m²'], ...(lt ? [['Pintura de ligação (área × taxa)', lt, 'L']] : []), ['Espessura média', esp, 'cm']], qtd: t, un: 't',
        pintura: lt > 0 ? { area: a, litros: lt, taxa: n(c.pintura_taxa) } : null,
        alerta: fora ? `Espessura média de ${num(esp)} cm fora da tolerância (projeto ${num(c.esp_projeto)} ± ${num(c.tolerancia)} cm): ${num(t, 2)} t aplicadas para ${num(prev, 2)} t previstas.` : null } } },
  taxas: { nome: 'Taxas por bandeja (ligante ou agregado)', linhasPapel: 15,
    cab: [{ k: 'material', l: 'Material' }, { k: 'taxa_projeto', l: 'Taxa de projeto (kg/m²)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (kg/m²)', t: 'n' }],
    lin: [{ k: 'local', l: 'Estaca / local' }, { k: 'bruto', l: 'Peso bruto (kg)', t: 'n' }, { k: 'bandeja', l: 'Peso da bandeja (kg)', t: 'n' }, { k: 'area', l: 'Área da bandeja (m²)', t: 'n' }],
    lc: [['Taxa (kg/m²)', (l) => (n(l.area) ? (n(l.bruto) - n(l.bandeja)) / n(l.area) : 0)]],
    calc: (c, ls) => { const tx = ls.filter((l) => n(l.area)).map((l) => (n(l.bruto) - n(l.bandeja)) / n(l.area)); const m = tx.length ? soma(tx, (x) => x) / tx.length : 0; const fora = n(c.taxa_projeto) && m && n(c.tolerancia) && Math.abs(m - n(c.taxa_projeto)) > n(c.tolerancia)
      return { res: [['Determinações', tx.length, ''], ['Taxa média', m, 'kg/m²'], ['Diferença para o projeto', n(c.taxa_projeto) ? m - n(c.taxa_projeto) : 0, 'kg/m²']], qtd: null, alerta: fora ? `Taxa média de ${num(m)} kg/m² fora da tolerância do projeto (${num(c.taxa_projeto)} ± ${num(c.tolerancia)}).` : null } } },
  tsd: { nome: 'TSD / TSS', linhasPapel: 20, cab: [{ k: 'taxa_brita', l: 'Taxa de brita de projeto (kg/m²)', t: 'n' }, { k: 'taxa_emulsao', l: 'Taxa de emulsão de projeto (L/m²)', t: 'n' },
      { k: 'dens_emulsao', l: 'Densidade da emulsão (kg/L)', t: 'n', def: 1, d: 'As taxas de RR-2C anotadas em kg/m² viram litros por esta densidade.' }],
    lin: [{ k: 'data', l: 'Data', t: 'd' }, { k: 'estaca_ini', l: 'Estaca inicial', t: 'n' }, { k: 'fr_ini', l: 'Fração inicial (m)', t: 'n' }, { k: 'estaca_fim', l: 'Estaca final', t: 'n' }, { k: 'fr_fim', l: 'Fração final (m)', t: 'n' }, { k: 'lado', l: 'Lado', op: LADO }, { k: 'largura', l: 'Largura (m)', t: 'n' },
      { k: 'tb1', l: 'Brita 1 (kg/m²)', t: 'n' }, { k: 'tb0', l: 'Brita 0 (kg/m²)', t: 'n' }, { k: 'te1', l: 'RR-2C 1º banho (kg/m²)', t: 'n' }, { k: 'te2', l: 'RR-2C 2º banho (kg/m²)', t: 'n' }, { k: 'te3', l: 'RR-2C 3º banho (kg/m²)', t: 'n' },
      { k: 'b1', l: 'Brita B1 pesada (kg)', t: 'n' }, { k: 'b0', l: 'Brita B0 pesada (kg)', t: 'n' }, { k: 'e1', l: 'Emulsão 1º banho medida (L)', t: 'n' }, { k: 'e2', l: 'Emulsão 2º banho medida (L)', t: 'n' }, { k: 'e3', l: 'Emulsão 3º banho medida (L)', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Brita (kg/m²)', (l, _i, _ls, c) => (ext(l) * n(l.largura) ? tsdB(l) / (ext(l) * n(l.largura)) : 0), (l, _i, _ls, c) => fora10(ext(l) * n(l.largura) ? tsdB(l) / (ext(l) * n(l.largura)) : 0, c.taxa_brita)],
      ['Emulsão (L/m²)', (l, _i, _ls, c) => (ext(l) * n(l.largura) ? tsdE(l, c) / (ext(l) * n(l.largura)) : 0), (l, _i, _ls, c) => fora10(ext(l) * n(l.largura) ? tsdE(l, c) / (ext(l) * n(l.largura)) : 0, c.taxa_emulsao)]],
    ql: (l) => ext(l) * n(l.largura),
    trecho: (l) => (temV(l.estaca_ini) ? { lado: l.lado || '', estaca_ini: pos(l.estaca_ini, l.fr_ini) / passo(), estaca_fim: pos(temV(l.estaca_fim) ? l.estaca_fim : l.estaca_ini, temV(l.estaca_fim) ? l.fr_fim : l.fr_ini) / passo(), largura: nn(l.largura), espessura: null, quantidade: Math.round(ext(l) * n(l.largura) * 10000) / 10000 } : null),
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), b = soma(ls, tsdB), e = soma(ls, (l) => tsdE(l, c))
      const tb = a ? b / a : 0, te = a ? e / a : 0
      return { mat: [['Brita', b, 'kg'], ['Emulsão', e, 'L']], res: [['Área executada', a, 'm²'], ['Brita aplicada', b, 'kg'], ['Taxa de brita no campo', tb, 'kg/m²'], ...(n(c.taxa_brita) ? [['Brita: diferença para o projeto', tb - n(c.taxa_brita), 'kg/m²']] : []), ['Emulsão aplicada', e, 'L'], ['Taxa de emulsão no campo', te, 'L/m²'], ...(n(c.taxa_emulsao) ? [['Emulsão: diferença para o projeto', te - n(c.taxa_emulsao), 'L/m²']] : [])], qtd: a, un: 'm²',
        alerta: fora10(tb, c.taxa_brita) || fora10(te, c.taxa_emulsao) ? `Taxa de campo mais de ${num(TOL_LIG)}% diferente da taxa de projeto.` : null } } },
  bgs: { nome: 'BGS: base e sub-base de brita graduada', linhasPapel: 30, cab: [{ k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }, { k: 'h_trab', l: 'Horas trabalhadas do caminhão (pagamento por hora)', t: 'n' }, { k: 'estaca_jazida', l: 'Estaca da jazida / pátio de BGS', t: 'n', d: 'Com a estaca, a ficha calcula o momento de transporte das viagens.' }],
    lin: [...E, { k: 'lado', l: 'Lado', op: LADO }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (m)', t: 'n' }, { k: 'viagens', l: 'Viagens', t: 'n' }, { k: 'horarios', l: 'Horários das viagens (07:10, 07:55…)' }, { k: 'placa', l: 'Placa / prefixo' }, { k: 'material', l: 'Tipo de material' }, { k: 'obs', l: 'Observação' }],
    lc: [['Volume aplicado (m³)', (l) => ext(l) * n(l.largura) * n(l.espessura)], ['Viagens contadas', (l) => vg(l)]],
    ql: (l) => ext(l) * n(l.largura) * n(l.espessura), espM: (l) => nn(l.espessura),
    calc: (c, ls) => { const va = soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura)), vt = soma(ls, (l) => vg(l)) * n(c.capacidade)
      const mom = c.estaca_jazida !== '' && c.estaca_jazida != null ? soma(ls, (l) => vg(l) * n(c.capacidade) * Math.abs((n(l.estaca_ini) + n(l.estaca_fim || l.estaca_ini)) / 2 - n(c.estaca_jazida)) * passo() / 1000) : 0
      return { res: [['Volume aplicado (ext. × larg. × esp.)', va, 'm³'], ['Volume transportado (viagens × capacidade)', vt, 'm³'], ['Diferença', vt - va, 'm³'], ...(mom ? [['Momento de transporte', mom, 'm³·km']] : [])], qtd: va, un: 'm³' } } },
  reciclagem: { nome: 'Reciclagem de base', linhasPapel: 15, cab: [{ k: 'taxa_cimento', l: 'Taxa de cimento de projeto (kg/m²)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (%)', t: 'n', def: 10 }, { k: 'saco_kg', l: 'Peso do saco de cimento (kg)', t: 'n', def: 50, d: 'Usado quando o cimento é anotado em sacos.' }],
    lin: [...E, { k: 'lado', l: 'Lado', op: LADO }, { k: 'servico_l', l: 'Serviço (como na ficha)' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (m)', t: 'n' }, { k: 'sacos', l: 'Cimento (sacos)', t: 'n' }, { k: 'cimento', l: 'Cimento (kg)', t: 'n' }, { k: 'brita', l: 'Brita (t)', t: 'n' }, { k: 'cascalho', l: 'Cascalho (m³)', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Volume (m³)', (l) => ext(l) * n(l.largura) * n(l.espessura)]],
    ql: (l) => ext(l) * n(l.largura), espM: (l) => nn(l.espessura),
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), v = soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura)), ci = soma(ls, (l) => n(l.cimento) + n(l.sacos) * (n(c.saco_kg) || 50)), ca = soma(ls, (l) => n(l.cascalho))
      return { mat: [['Cimento', ci, 'kg'], ['Brita', soma(ls, (l) => n(l.brita)), 't'], ['Cascalho', ca, 'm³']], res: [['Área reciclada', a, 'm²'], ['Volume', v, 'm³'], ['Cimento', ci, 'kg'], ['Consumo de cimento', a ? ci / a : 0, 'kg/m²'], ...(n(c.taxa_cimento) ? [['Cimento: diferença para o projeto', (a ? ci / a : 0) - n(c.taxa_cimento), 'kg/m²'], ['Cimento planejado para a área', a * n(c.taxa_cimento), 'kg']] : []), ['Cimento por volume', v ? ci / v : 0, 'kg/m³'], ['Cimento em sacos de 50 kg', ci / 50, 'sc'], ['Brita', soma(ls, (l) => n(l.brita)), 't'], ['Brita por área', a ? soma(ls, (l) => n(l.brita)) * 1000 / a : 0, 'kg/m²'], ...(ca ? [['Cascalho', ca, 'm³']] : [])], qtd: a, un: 'm²',
        alerta: n(c.taxa_cimento) && a && Math.abs(ci / a - n(c.taxa_cimento)) / n(c.taxa_cimento) > (n(c.tolerancia) || 10) / 100 ? `Consumo de cimento de ${num(ci / a)} kg/m² fora do projeto (${num(c.taxa_cimento)} kg/m² ± ${num(n(c.tolerancia) || 10)}%).` : null } } },
  micro: { nome: 'Microrrevestimento', linhasPapel: 15, cab: [{ k: 'taxa_agregado', l: 'Taxa de agregado de projeto (kg/m²)', t: 'n' }, { k: 'taxa_emulsao', l: 'Taxa de emulsão de projeto (L/m²)', t: 'n' }, { k: 'esp_projeto', l: 'Espessura de projeto (mm)', t: 'n' }, { k: 'densidade', l: 'Densidade da mistura (t/m³)', t: 'n', def: 2.2 },
      { k: 'cap_g', l: 'Carga da usina grande (t)', t: 'n', def: 16 }, { k: 'cap_m', l: 'Carga da usina média (t)', t: 'n', def: 15 }, { k: 'cap_p', l: 'Carga da usina pequena (t)', t: 'n', def: 14 }],
    lin: [...E, { k: 'lado', l: 'Lado / faixa', op: LADO }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'vg_g', l: 'Viagens usina grande', t: 'n' }, { k: 'vg_m', l: 'Viagens usina média', t: 'n' }, { k: 'vg_p', l: 'Viagens usina pequena', t: 'n' }, { k: 'conchas', l: 'Conchas', t: 'n' }, { k: 'camada', l: 'Camada', op: ['1ª', '2ª', 'Bloqueio'] },
      { k: 'agregado', l: 'Agregado (kg)', t: 'n' }, { k: 'emulsao', l: 'Emulsão (L)', t: 'n' }, { k: 'filer', l: 'Fíler / cimento (kg)', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Massa pelas viagens (t)', (l, _i, _ls, c) => n(l.vg_g) * n(c.cap_g) + n(l.vg_m) * n(c.cap_m) + n(l.vg_p) * n(c.cap_p)], ['Agregado (kg/m²)', (l) => (ext(l) * n(l.largura) ? n(l.agregado) / (ext(l) * n(l.largura)) : 0), (l, _i, _ls, c) => fora10(ext(l) * n(l.largura) ? n(l.agregado) / (ext(l) * n(l.largura)) : 0, c.taxa_agregado)]],
    ql: (l) => ext(l) * n(l.largura),
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), ag = soma(ls, (l) => n(l.agregado)), em = soma(ls, (l) => n(l.emulsao)), fi = soma(ls, (l) => n(l.filer)); const mv = soma(ls, (l) => n(l.vg_g) * n(c.cap_g) + n(l.vg_m) * n(c.cap_m) + n(l.vg_p) * n(c.cap_p))
      const ta = a ? ag / a : 0, te = a ? em / a : 0; const esp = a && n(c.densidade) ? (ag + fi) / 1000 / n(c.densidade) / a * 1000 : 0
      return { mat: [['Agregado', ag, 'kg'], ['Emulsão', em, 'L'], ['Fíler', fi, 'kg']], res: [['Área executada', a, 'm²'], ...(mv ? [['Massa pelas viagens das usinas', mv, 't'], ['Taxa pela massa das viagens', a ? mv * 1000 / a : 0, 'kg/m²']] : []), ['Agregado', ag, 'kg'], ['Taxa de agregado no campo', ta, 'kg/m²'], ...(n(c.taxa_agregado) ? [['Agregado: diferença para o projeto', ta - n(c.taxa_agregado), 'kg/m²']] : []),
        ['Emulsão', em, 'L'], ['Taxa de emulsão no campo', te, 'L/m²'], ...(n(c.taxa_emulsao) ? [['Emulsão: diferença para o projeto', te - n(c.taxa_emulsao), 'L/m²']] : []), ['Espessura estimada', esp, 'mm']], qtd: a, un: 'm²',
        alerta: fora10(ta, c.taxa_agregado) || fora10(te, c.taxa_emulsao) ? `Taxa de campo mais de ${num(TOL_LIG)}% diferente da taxa de projeto.` : n(c.esp_projeto) && esp && Math.abs(esp - n(c.esp_projeto)) / n(c.esp_projeto) > 0.15 ? `Espessura estimada de ${num(esp)} mm mais de 15% diferente do projeto (${num(c.esp_projeto)} mm).` : null } } },
  imprimacao: { nome: 'Imprimação e pintura de ligação', linhasPapel: 15, cab: [{ k: 'material', l: 'Ligante (CM-30, emulsão…)' }, { k: 'taxa_projeto', l: 'Taxa de projeto (L/m²)', t: 'n' },
      { k: 'taxa_un', l: 'Taxa da ficha anotada em', op: ['L/m²', 'kg/m²'], def: 'L/m²', d: 'A ficha de pintura de ligação em papel traz a taxa em kg/m².' }, { k: 'dens_lig', l: 'Densidade do ligante (kg/L)', t: 'n', def: 1, d: 'Só para taxa em kg/m²: litros = área × taxa ÷ densidade.' }],
    lin: [...E, { k: 'lado', l: 'Lado', op: LADO }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'material', l: 'Material' }, { k: 'litros', l: 'Ligante aplicado (L)', t: 'n' }, { k: 'taxa', l: 'Taxa informada', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Ligante (L)', (l, _i, _ls, c) => ligL(l, c)], ['Taxa (L/m²)', (l, _i, _ls, c) => (ext(l) * n(l.largura) ? ligL(l, c) / (ext(l) * n(l.largura)) : 0), (l, _i, _ls, c) => fora10(ext(l) * n(l.largura) ? ligL(l, c) / (ext(l) * n(l.largura)) : 0, c.taxa_projeto)]],
    ql: (l) => ext(l) * n(l.largura),
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), lt = soma(ls, (l) => ligL(l, c)); const tx = a ? lt / a : 0
      return { mat: [[c.material || 'Ligante', lt, 'L']], res: [['Área executada', a, 'm²'], ['Ligante aplicado', lt, 'L'], ['Taxa de campo', tx, 'L/m²'], ...(n(c.taxa_projeto) ? [['Diferença para o projeto', tx - n(c.taxa_projeto), 'L/m²']] : [])], qtd: a, un: 'm²',
        alerta: fora10(tx, c.taxa_projeto) ? `Taxa de ${num(tx)} L/m² mais de ${num(TOL_LIG)}% diferente do projeto (${num(c.taxa_projeto)}).` : null } } },
  reparo: { nome: 'Reparo profundo e remendos', linhasPapel: 15, cab: [{ k: 'trecho', l: 'Trecho / local' }, { k: 'equipamento', l: 'Equipamento (código de frota)' }, { k: 'operador', l: 'Operador' }, { k: 'area_revisao', l: 'Área da revisão de projeto (m²)', t: 'n', d: 'Quantidade aprovada ou em análise na revisão de projeto.' }, { k: 'preco', l: 'Preço unitário do item (R$/m²)', t: 'n', d: 'Para calcular o reflexo financeiro da diferença.' }],
    lin: [{ k: 'segmento', l: 'Estaca inicial / segmento' }, { k: 'lado', l: 'Lado', op: LADO }, { k: 'posicao', l: 'Posição', op: ['Bordo', 'Eixo'] }, { k: 'solucao', l: 'Solução' }, { k: 'comprimento', l: 'Comprimento (m)', t: 'n' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (cm ou m)', t: 'n' }, { k: 'area_projeto', l: 'Área de projeto (m²)', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Área (m²)', (l) => n(l.comprimento) * n(l.largura)], ['Espessura (cm)', (l) => espCm(l.espessura), null, null, 1], ['Volume (m³)', (l) => n(l.comprimento) * n(l.largura) * espCm(l.espessura) / 100]],
    conf: (_c, ls) => avisoEsp(ls),
    // o segmento digitado como número de estaca vira o trecho do reparo (estaca inicial + comprimento)
    trecho: (l) => (/^\d+([.,]\d+)?$/.test(String(l.segmento || '').trim()) ? { lado: l.lado || '', estaca_ini: n(l.segmento), estaca_fim: Math.round((n(l.segmento) + n(l.comprimento) / passo()) * 1000) / 1000, largura: nn(l.largura), espessura: nn(l.espessura) != null ? espCm(l.espessura) / 100 : null, quantidade: n(l.comprimento) * n(l.largura) } : null),
    calc: (c, ls) => { const a = soma(ls, (l) => n(l.comprimento) * n(l.largura)), pj = soma(ls, (l) => n(l.area_projeto))
      return { res: [['Reparos', ls.length, ''], ['Área executada', a, 'm²'], ['Volume', soma(ls, (l) => n(l.comprimento) * n(l.largura) * espCm(l.espessura) / 100), 'm³'], ...(pj ? [['Área de projeto', pj, 'm²'], ['Executado − projeto', a - pj, 'm²']] : []), ...(n(c.area_revisao) ? [['Área da revisão de projeto', n(c.area_revisao), 'm²'], ['Executado − revisão', a - n(c.area_revisao), 'm²']] : []),
        ...(n(c.preco) && pj ? [['Reflexo financeiro (executado − projeto)', (a - pj) * n(c.preco), 'R$']] : []), ...(n(c.preco) && n(c.area_revisao) ? [['Reflexo financeiro da revisão (revisão − projeto)', (n(c.area_revisao) - pj) * n(c.preco), 'R$'], ['Executado sem cobertura da revisão', Math.max(a - n(c.area_revisao), 0) * n(c.preco), 'R$']] : [])], qtd: a, un: 'm²',
        alerta: pj && a > pj * 1.05 ? `Área executada ${num(a)} m² acima da de projeto (${num(pj)} m²): confirme se há revisão com reflexo financeiro.` : null } } },
  cubacao: { nome: 'Cubação por estaca (áreas de seção)', linhasPapel: 25, cab: [{ k: 'local', l: 'Local / trecho' }, { k: 'fonte', l: 'Fonte e versão do levantamento' }, { k: 'empolamento', l: 'Empolamento (%)', t: 'n', d: 'Opcional: volume solto = volume no corte × (1 + empolamento).' }],
    lin: [{ k: 'estaca', l: 'Estaca', t: 'n' }, { k: 'corte', l: 'Área de corte (m²)', t: 'n' }, { k: 'aterro', l: 'Área de aterro (m²)', t: 'n' }],
    lc: [['Distância (m)', (l, i, ls) => (i ? Math.abs(n(l.estaca) - n(ls[i - 1].estaca)) * passo() : 0)], ['Volume de corte (m³)', (l, i, ls) => (i ? (n(l.corte) + n(ls[i - 1].corte)) / 2 * Math.abs(n(l.estaca) - n(ls[i - 1].estaca)) * passo() : 0)], ['Volume de aterro (m³)', (l, i, ls) => (i ? (n(l.aterro) + n(ls[i - 1].aterro)) / 2 * Math.abs(n(l.estaca) - n(ls[i - 1].estaca)) * passo() : 0)]],
    calc: (c, ls) => { const v = (k) => ls.slice(1).reduce((a, l, i) => a + (n(l[k]) + n(ls[i][k])) / 2 * Math.abs(n(l.estaca) - n(ls[i].estaca)) * passo(), 0); const vc = v('corte'), va = v('aterro')
      return { res: [['Seções', ls.length, ''], ['Extensão', ls.length > 1 ? Math.abs(n(ls[ls.length - 1].estaca) - n(ls[0].estaca)) * passo() : 0, 'm'], ['Volume de corte', vc, 'm³'], ['Volume de aterro', va, 'm³'], ['Corte − aterro', vc - va, 'm³'], ...(n(c.empolamento) ? [['Volume de corte solto', vc * (1 + n(c.empolamento) / 100), 'm³']] : [])], qtd: vc || va, un: 'm³' } } },
  fresa: { nome: 'Fresagem', linhasPapel: 15, cab: [{ k: 'equipamento', l: 'Fresadora (código de frota)' }, { k: 'operador', l: 'Operador' }, { k: 'local', l: 'Trecho' }],
    lin: [...E, { k: 'lado', l: 'Lado', op: LADO }, { k: 'posicao', l: 'Posição', op: ['Bordo', 'Eixo'] }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (cm ou m)', t: 'n' }, { k: 'viagens', l: 'Viagens', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Comprimento (m)', (l) => ext(l)], ['Área (m²)', (l) => ext(l) * n(l.largura)], ['Espessura (cm)', (l) => espCm(l.espessura), null, null, 1]],
    conf: (_c, ls) => avisoEsp(ls),
    ql: (l) => ext(l) * n(l.largura), espM: (l) => (nn(l.espessura) != null ? espCm(l.espessura) / 100 : null),
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)); return { res: [['Área fresada', a, 'm²'], ['Volume fresado', soma(ls, (l) => ext(l) * n(l.largura) * espCm(l.espessura) / 100), 'm³'], ['Viagens', soma(ls, (l) => n(l.viagens)), '']], qtd: a, un: 'm²' } } },
  dreno: { nome: 'Drenagem', linhasPapel: 15, cab: [],
    lin: [{ k: 'dispositivo', l: 'Dispositivo (bueiro, sarjeta, dreno)' }, { k: 'diametro', l: 'Diâmetro' }, ...E, { k: 'metros', l: 'Metros', t: 'n', d: 'Em branco: pelas estacas.' }, { k: 'bocas', l: 'Bocas', t: 'n' }, { k: 'obs', l: 'Observação' }],
    lc: [['Metros executados', (l) => n(l.metros) || ext(l)]], ql: (l) => n(l.metros) || ext(l),
    calc: (c, ls) => { const g = {}; for (const l of ls) g[l.dispositivo || '—'] = (g[l.dispositivo || '—'] || 0) + (n(l.metros) || ext(l)); const t = soma(Object.values(g), (x) => x)
      return { res: [...Object.entries(g).map(([k, v]) => [k, v, 'm']), ['Total', t, 'm'], ['Bocas', soma(ls, (l) => n(l.bocas)), 'un']], qtd: t, un: 'm' } } },
  conserva: { nome: 'Limpeza e conserva', linhasPapel: 15, cab: [{ k: 'local', l: 'Trecho / local' }],
    lin: [{ k: 'servico', l: 'Serviço (roçada, limpeza, tapa-buraco)' }, { k: 'km_ini', l: 'Km inicial', t: 'n' }, { k: 'km_fim', l: 'Km final', t: 'n' }, { k: 'quantidade', l: 'Quantidade', t: 'n' }, { k: 'unidade', l: 'Unidade' }, { k: 'obs', l: 'Observação' }],
    calc: (c, ls) => { const g = {}; for (const l of ls) { const k = `${l.servico || '—'} (${l.unidade || 'un'})`; g[k] = (g[k] || 0) + n(l.quantidade) } const us = [...new Set(ls.map((l) => l.unidade || 'un'))]
      return { res: Object.entries(g).map(([k, v]) => [k, v, '']), qtd: us.length === 1 ? soma(ls, (l) => n(l.quantidade)) : null, un: us[0] } } },
  topografia: { nome: 'Topografia: locação e nivelamento', linhasPapel: 15, cab: [],
    lin: [...E, { k: 'cota', l: 'Cota', t: 'n' }, { k: 'liberado', l: 'Serviço liberado' }],
    calc: (c, ls) => ({ res: [['Trechos liberados', ls.filter((l) => l.liberado).length, ''], ['Extensão liberada', soma(ls, ext), 'm']], qtd: null }) },
  diario_eh: { nome: 'Diário de equipamentos (hora a hora)', linhasPapel: 20, cab: [],
    lin: [{ k: 'equipamento', l: 'Equipamento' }, { k: 'inicio', l: 'Início', t: 'h' }, { k: 'fim', l: 'Fim', t: 'h' }, { k: 'situacao', l: 'Situação', op: ['Trabalhando', 'Parado'] }, { k: 'motivo', l: 'Motivo da parada' }],
    lc: [['Horas', (l) => horas(l.inicio, l.fim)]],
    calc: (c, ls) => { const p = soma(ls.filter((l) => l.situacao !== 'Parado'), (l) => horas(l.inicio, l.fim)), x = soma(ls.filter((l) => l.situacao === 'Parado'), (l) => horas(l.inicio, l.fim))
      return { res: [['Horas produtivas', p, 'h'], ['Horas paradas', x, 'h'], ['Aproveitamento', p + x ? p / (p + x) * 100 : 0, '%']], qtd: null } } },
  bota_dentro: { nome: 'Bota-dentro e caminhões por escavadeira (memória de serviço)', linhasPapel: 18,
    cab: [{ k: 'operador', l: 'Operador' }, { k: 'carga', l: 'Escavadeira (código de frota)' }, { k: 'horim_ini', l: 'Horímetro inicial', t: 'n' }, { k: 'horim_fim', l: 'Horímetro final', t: 'n' }, { k: 'local', l: 'Trecho' }, { k: 'tratamento', l: 'Tratamento' }, { k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }, { k: 'dt_min', l: 'DT mínimo (km)', t: 'n' }],
    lin: [{ k: 'inicio', l: 'Início', t: 'h' }, { k: 'fim', l: 'Fim', t: 'h' }, { k: 'modo', l: 'BD / CB', op: ['BD', 'CB'] }, { k: 'o_ini', l: 'Origem: estaca inicial', t: 'n' }, { k: 'o_fim', l: 'Origem: estaca final', t: 'n' }, { k: 'o_serv', l: 'Origem: tipo de serviço' }, { k: 'lado', l: 'Lado', op: ['D', 'E'] }, { k: 'afast', l: 'Afastamento (m)', t: 'n' }, { k: 'viagens', l: 'Nº de viagens', t: 'n' },
      { k: 'd_ini', l: 'Destino: estaca inicial', t: 'n' }, { k: 'd_fim', l: 'Destino: estaca final', t: 'n' }, { k: 'd_serv', l: 'Destino: tipo de serviço' }, { k: 'classe', l: 'Serviço', op: ['Terraplenagem', 'Pavimentação', 'Drenagem', 'Outros'] }, { k: 'obs', l: 'Observação' }],
    lc: [['Volume (m³)', (l, _i, _ls, c) => n(l.viagens) * n(c.capacidade)], ['DMT (km)', (l, _i, _ls, c) => dmtBD(l, c)]],
    trecho: (l, c) => (l.d_ini !== '' && l.d_ini != null ? { lado: l.lado || '', estaca_ini: n(l.d_ini), estaca_fim: nn(l.d_fim) ?? n(l.d_ini), quantidade: n(l.viagens) * n(c.capacidade) || null } : null),
    calc: (c, ls) => { const v = soma(ls, (l) => n(l.viagens)), vol = v * n(c.capacidade); const mom = soma(ls.filter((l) => l.modo !== 'BD'), (l) => n(l.viagens) * n(c.capacidade) * dmtBD(l, c)); const h = n(c.horim_fim) > n(c.horim_ini) ? n(c.horim_fim) - n(c.horim_ini) : 0
      const g = {}; for (const l of ls) { const k = l.classe || 'Sem classe'; g[k] = (g[k] || 0) + n(l.viagens) * n(c.capacidade) }
      return { res: [['Viagens', v, ''], ['Volume (viagens × capacidade)', vol, 'm³'], ...(Object.keys(g).length > 1 ? Object.entries(g).map(([k, x]) => [k, x, 'm³']) : []), ['Momento de transporte (caminhões)', mom, 'm³·km'], ...(h ? [['Horas da escavadeira', h, 'h'], ['Produção da escavadeira', vol / h, 'm³/h']] : [])], qtd: vol, un: 'm³', momento: mom } } },
  viagens_cbuq: { nome: 'Acompanhamento de viagens de CBUQ (por motorista)', linhasPapel: 14, assin: ['Apontador da usina', 'Apontador do campo'],
    cab: [{ k: 'motorista', l: 'Motorista' }, { k: 'placa', l: 'Placa / prefixo' }],
    lin: [{ k: 'saida', l: 'Hora de saída', t: 'h' }, { k: 'chegada', l: 'Hora de chegada', t: 'h' }, { k: 'faixa', l: 'Material (faixa B / faixa C)' }, { k: 'peso', l: 'Quantidade (t)', t: 'n' }, { k: 'temp', l: 'Temperatura (°C)', t: 'n' }, { k: 'local', l: 'Local de descarga (km)' }, { k: 'lado', l: 'Lado', op: LADO }],
    lc: [['Tempo de viagem (h)', (l) => horas(l.saida, l.chegada)]],
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.peso)); const tp = ls.filter((l) => l.saida && l.chegada).map((l) => horas(l.saida, l.chegada))
      return { res: [['Viagens', ls.length, ''], ['Toneladas transportadas', t, 't'], ['Tempo médio de viagem', tp.length ? soma(tp, (x) => x) / tp.length * 60 : 0, 'min']], qtd: null } } },
  monitoramento: { nome: 'Monitoramento de viagens de caminhões', linhasPapel: 25, cab: [],
    lin: [{ k: 'placa', l: 'Placa' }, { k: 'empresa', l: 'Empresa' }, { k: 'motorista', l: 'Motorista' }, { k: 'saida', l: 'Saída', t: 'h' }, { k: 'retorno', l: 'Retorno', t: 'h' }, { k: 'material', l: 'Material' }, { k: 'volume', l: 'Volume (m³)', t: 'n' }, { k: 'ticket', l: 'Ticket' }],
    lc: [['Tempo total (h)', (l) => horas(l.saida, l.retorno)]],
    calc: (c, ls) => { const tp = ls.filter((l) => l.saida && l.retorno).map((l) => horas(l.saida, l.retorno)); const g = {}; for (const l of ls) { const k = String(l.placa || '—').toUpperCase(); g[k] = (g[k] || 0) + 1 }
      return { res: [['Viagens', ls.length, ''], ['Caminhões', Object.keys(g).length, ''], ['Volume', soma(ls, (l) => n(l.volume)), 'm³'], ['Ciclo médio', tp.length ? soma(tp, (x) => x) / tp.length * 60 : 0, 'min']], qtd: null } } },
  pesagem: { nome: 'Controle de pesagem de caminhões', linhasPapel: 20, cab: [],
    lin: [{ k: 'placa', l: 'Placa' }, { k: 'motorista', l: 'Motorista' }, { k: 'nf', l: 'Nº da nota fiscal ou ticket' }, { k: 'saida', l: 'Saída da usina', t: 'h' }, { k: 'chegada', l: 'Chegada no trecho', t: 'h' }, { k: 'bruto', l: 'Bruto (t)', t: 'n' }, { k: 'tara', l: 'Tara (t)', t: 'n' },
      { k: 'retorno', l: 'Retorno (t)', t: 'n' }, { k: 'material', l: 'Material' }, { k: 'obs', l: 'Observação' }],
    lc: [['Líquido (t)', (l) => n(l.bruto) - n(l.tara)], ['Aplicado: líquido − retorno (t)', (l) => pesoAp(l)]],
    conf: (_c, ls) => ls.map((l, i) => (n(l.retorno) > n(l.bruto) - n(l.tara) + 0.0005 ? `Linha ${i + 1}: o retorno (${num(n(l.retorno), 2)} t) é maior que o líquido pesado (${num(n(l.bruto) - n(l.tara), 2)} t).` : null)).filter(Boolean),
    calc: (c, ls) => { const g = {}; for (const l of ls) { const k = l.material || 'Sem material'; g[k] = (g[k] || 0) + pesoAp(l) } const ret = soma(ls, (l) => n(l.retorno))
      return { res: [['Pesagens', ls.length, ''], ...(Object.keys(g).length > 1 ? Object.entries(g).map(([k, v]) => [k, v, 't']) : []), ['Total líquido', soma(ls, (l) => n(l.bruto) - n(l.tara)), 't'], ...(ret ? [['Retorno', ret, 't'], ['Aplicado (líquido − retorno)', soma(ls, pesoAp), 't']] : [])], qtd: null } } },
  oleo_queima: { nome: 'Saídas de óleo de queima', linhasPapel: 16, cab: [{ k: 'deposito', l: 'Depósito / tanque' }],
    lin: [{ k: 'placa', l: 'Placa' }, { k: 'empresa', l: 'Empresa' }, { k: 'nf', l: 'Nota fiscal do material entregue' }, { k: 'fornecedor', l: 'Fornecedor do material' }, { k: 'hora', l: 'Hora do abastecimento', t: 'h' }, { k: 'motivo', l: 'Motivo' }, { k: 'litros', l: 'Quantidade (L)', t: 'n' }, { k: 'responsavel', l: 'Responsável pelo fornecimento' }],
    calc: (c, ls) => ({ res: [['Saídas', ls.length, ''], ['Óleo de queima fornecido', soma(ls, (l) => n(l.litros)), 'L']], qtd: null, est: 'saida', mat: [['Óleo de queima fornecido', soma(ls, (l) => n(l.litros)), 'L']] }) },
  areia: { nome: 'Retirada de areia (areal)', linhasPapel: 16, assin: ['Motorista', 'Apontador'], cab: [{ k: 'areal', l: 'Areal' }],
    lin: [{ k: 'ticket', l: 'Nº do ticket' }, { k: 'placa', l: 'Placa' }, { k: 'motorista', l: 'Motorista' }, { k: 'saida', l: 'Saída do areal', t: 'h' }, { k: 'chegada', l: 'Chegada no trecho', t: 'h' }, { k: 'volume', l: 'Volume (m³)', t: 'n' }, { k: 'material', l: 'Material' }, { k: 'local', l: 'Local de descarga' }],
    calc: (c, ls) => ({ res: [['Viagens', ls.length, ''], ['Volume retirado', soma(ls, (l) => n(l.volume)), 'm³']], qtd: null, est: 'entrada', mat: [['Areia retirada', soma(ls, (l) => n(l.volume)), 'm³']] }) },
}

// folha em branco para o apontador, já com obra, serviço, data e frente preenchidos
// cabeçalho inicial de uma ficha nova: padrões do tipo e, por cima, os parâmetros técnicos do planejamento aprovado
export const cabPadrao = (tipo) => Object.fromEntries(TIPOS[tipo].cab.filter((c) => c.def != null).map((c) => [c.k, c.def]))
const MAPA_PARAM = { aplicacao: { densidade: 'densidade_cbuq', esp_projeto: 'esp_cbuq_cm', tolerancia: 'tol_esp_cm' }, usina: { teor_projeto: 'teor_cap_pct', teor_b: 'teor_cap_b_pct', teor_c: 'teor_cap_c_pct' }, imprimacao: { taxa_projeto: 'taxa_imprimacao' },
  tsd: { taxa_brita: 'taxa_brita_tsd', taxa_emulsao: 'taxa_emulsao_tsd' }, micro: { densidade: 'densidade_micro', esp_projeto: 'esp_micro_mm' } }
export function aplicarParametros(tipo, cab, pp) { for (const [campo, chave] of Object.entries(MAPA_PARAM[tipo] || {})) if (pp?.[chave] != null && pp[chave] !== '') cab[campo] = pp[chave]; return cab }

function imprimirEmBranco(tipo, f, obra) {
  const T = TIPOS[tipo]; const esc = (s) => String(s ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]))
  const cab = [['Obra', `${obra.codigo} · ${obra.nome}`], ['Data', dataBR(f.data)], ['Serviço', f.servico], ['Frente / equipe', f.frente || ''], ...T.cab.map((c) => [rotulo(c.l), f.cabecalho?.[c.k] ?? ''])]
  const html = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>${esc(T.nome)}</title><style>
    body{font:12px Arial,sans-serif;margin:18px;color:#000} h1{font-size:16px;margin:0 0 2px} .sub{margin:0 0 10px}
    .cab{display:grid;grid-template-columns:repeat(3,1fr);gap:4px 14px;margin-bottom:10px} .cab div{border-bottom:1px solid #000;padding:3px 0;min-height:18px} .cab b{font-weight:600}
    table{width:100%;border-collapse:collapse} th,td{border:1px solid #000;padding:4px;height:22px} th{background:#eee;font-size:11px} td.n{width:26px;text-align:center}
    .ass{display:grid;grid-template-columns:repeat(3,1fr);gap:30px;margin-top:38px;text-align:center} .ass div{border-top:1px solid #000;padding-top:4px} @media print{button{display:none}}
  </style></head><body><h1>EAR · DAS Engenharia · ${esc(T.nome)}</h1><p class="sub">Ficha do apontador. Entregar ao controller no fim do expediente.</p>
  <div class="cab">${cab.map(([l, v]) => `<div><b>${esc(l)}:</b> ${esc(v)}</div>`).join('')}</div>
  <table><thead><tr><th>Nº</th>${T.lin.map((c) => `<th>${esc(rotulo(c.l))}</th>`).join('')}${(T.assin || ['Visto']).map((a) => `<th>${esc(a)}</th>`).join('')}</tr></thead><tbody>
  ${Array.from({ length: T.linhasPapel }, (_, i) => `<tr><td class="n">${i + 1}</td>${T.lin.map(() => '<td></td>').join('')}${(T.assin || ['Visto']).map(() => '<td></td>').join('')}</tr>`).join('')}</tbody></table>
  <p>Observações (chuva, parada, retrabalho, motivo de baixa produção): ____________________________________________________________</p>
  <div class="ass"><div>Apontador</div><div>Encarregado</div><div>Controller (conferência)</div></div><script>window.onload=()=>window.print()</script></body></html>`
  const w = window.open('', '_blank'); if (!w) return avisar('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.')
  w.document.write(html); w.document.close()
}

// `local`: a ficha ainda está só neste aparelho (lançamento sem internet). Digita e guarda; conferir, preço e leitura por foto ficam para depois do envio.
export function Editor({ id, itens, insumos, depositos, veiculos, equipamentos, onClose, local }) {
  const { obra, servicos, eh, campo, regra } = useApp()
  defTolLig(regra ? regra('ligante_tolerancia_pct', 10) : 10)
  const apont = eh('apontador') || !!local; const [foto, setFoto] = useState(null)   // o apontador digita e anexa a foto; conferir, item do contrato e preços ficam com o controller
  const [ia, setIa] = useState(false)
  const [ctx, setCtx] = useState({ tickets: [], mats: [], preco: null, forn: [] }); const [todosIns, setTodosIns] = useState(false)
  const [f, setF] = useState(null); const [ls, setLs] = useState([]); const [ids, setIds] = useState([]); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false); const [sujo, setSujo] = useState(false)
  const carregar = async () => {
    if (local) { const it = local.item; setF({ ...it.dados, id: it.id, obra_id: it.obra_id }); setLs(it.linhas?.length ? it.linhas.map((l) => ({ ...l })) : [{}]); setIds([]); setSujo(!!local.novo); setFoto(it.fotos?.[0] || null)
      setCtx({ tickets: [], mats: (local.materiais || []).filter((m) => m.servico === it.dados.servico).map((m) => m.insumo_id), preco: null, forn: [] }); return }
    const [fi, li] = await Promise.all([q(sb.from('fichas').select('*').eq('id', id).single()), q(sb.from('ficha_linhas').select('*').eq('ficha_id', id).order('ordem'))])
    setF(fi); setLs(li.length ? li.map((l) => ({ ...l.dados })) : [{}]); setIds(li.map((l) => l.id)); setSujo(false)
    // tickets da usina no dia (conferência da aplicação) e materiais do serviço (filtro da lista de insumos)
    const [tk, sm] = await Promise.all([fi.tipo === 'aplicacao' ? sb.rpc('usina_tickets_dia', { p_obra: fi.obra_id, p_data: fi.data }).then((x) => x.data || []) : [], apont ? (campo?.materiais || []).filter((m) => m.servico === fi.servico).map((m) => m.insumo_id) : sb.from('servico_materiais').select('insumo_id').eq('servico', fi.servico).then((x) => (x.data || []).map((y) => y.insumo_id))])
    const pr = !apont && fi.tipo === 'viagens' && fi.cabecalho?.veiculo_id ? (await sb.rpc('viagem_preco', { p_obra: fi.obra_id, p_veiculo: fi.cabecalho.veiculo_id, p_data: fi.data })).data?.[0] || null : null
    const fo = !apont && fi.tipo === 'pesagem' ? await sb.from('fornecedores').select('id, razao').order('razao').then((x) => x.data || []) : []
    setCtx({ tickets: tk, mats: sm, preco: pr, forn: fo }) }
  useEffect(() => { carregar().catch((e) => setErr(e.message)) /* eslint-disable-next-line */ }, [id, local?.item?.id])
  if (!f) return <Modal titulo="Ficha" onClose={() => onClose(false)}>{err ? <Erro msg={err} /> : <Carregando />}</Modal>
  const T = TIPOS[f.tipo]; const edita = !f.conferida
  const validas = ls.filter((l) => Object.values(l).some((v) => v !== '' && v != null))
  const r = T.calc(f.cabecalho || {}, validas)
  const avisos = T.conf ? T.conf(f.cabecalho || {}, validas, ctx) : []
  const lcs = (T.lc || []).filter((x) => !x[3] || x[3](ctx, f.cabecalho || {}))   // coluna calculada que depende do preço só aparece para quem pode ver o preço
  const pv = f.tipo === 'viagens' && ctx.preco && Number(ctx.preco.preco) > 0 ? ctx.preco : null
  const valorViagens = !pv ? null : pv.modalidade === 'viagem' ? validas.length * Number(pv.preco) : pv.modalidade === 'momento' ? (r.momento || 0) * Number(pv.preco) : null
  const pint = f.cabecalho?._pint || {}
  const tk = f.cabecalho?._tk || {}; const tkCompleto = f.tipo === 'pesagem' && !!(tk.fornecedor_id && tk.insumo_id && tk.deposito_id)
  // materiais consumidos: o controller diz qual insumo do cadastro é cada um e de qual depósito saiu
  const mats = (r.mat || []).filter(([, v]) => v > 0); const mSel = f.cabecalho?._mat || {}
  const setMat = (rot, k, v) => setCab('_mat', { ...mSel, [rot]: { ...mSel[rot], [k]: v } })
  const setL = (i, k, v) => { setLs(ls.map((l, j) => (j === i ? { ...l, [k]: v } : l))); setSujo(true) }
  const setCab = (k, v) => { setF({ ...f, cabecalho: { ...f.cabecalho, [k]: v } }); setSujo(true) }
  const setCabs = (o) => { setF((x) => ({ ...x, cabecalho: { ...x.cabecalho, ...o } })); setSujo(true) }
  // só os materiais do serviço da ficha (Cadastros › Serviços); o que já foi escolhido continua na lista
  const insServ = ctx.mats.length && !todosIns ? insumos.filter((i) => ctx.mats.includes(i.id) || Object.values(mSel).some((m) => m?.insumo_id === i.id) || pint.insumo_id === i.id) : insumos
  const origens = depositos.filter((d) => d.ativo !== false && ['Jazida', 'Caixa de empréstimo', 'Areal', 'Pátio', 'Usina'].includes(d.tipo))
  const escolherOrigem = async (idDep) => { const d = depositos.find((x) => x.id === idDep); if (!d) return setCabs({ origem_id: '' })
    const loc = (await sb.rpc('deposito_local', { p_deposito: d.id, p_data: f.data })).data?.[0] || d
    setCabs({ origem_id: d.id, destino: d.nome, ...(loc.estaca != null ? { estaca_origem: daEstaca(loc.estaca) } : {}), ...(loc.afastamento_m != null ? { afast: loc.afastamento_m } : {}) }) }
  const escolherUsina = async (idDep) => { const d = depositos.find((x) => x.id === idDep); if (!d) return setCabs({ usina_id: '' })
    const loc = (await sb.rpc('deposito_local', { p_deposito: d.id, p_data: f.data })).data?.[0] || d
    setCabs({ usina_id: d.id, ...(d.densidade ? { densidade: d.densidade } : {}), ...(loc.estaca != null ? { usina_estaca: daEstaca(loc.estaca) } : {}), ...(loc.afastamento_m != null ? { usina_afast: loc.afastamento_m } : {}) }) }
  const escolherVeiculo = async (idV) => { const v = veiculos.find((x) => x.id === idV); if (!v) { setCtx((c) => ({ ...c, preco: null })); return setCabs({ veiculo_id: '' }) }
    const cub = (await sb.rpc('cubagem_em', { p_veiculo: v.id, p_data: f.data })).data   // cubagem em vigor na data da ficha
    if (!apont) sb.rpc('viagem_preco', { p_obra: f.obra_id, p_veiculo: v.id, p_data: f.data }).then((x) => setCtx((c) => ({ ...c, preco: x.data?.[0] || null })))   // preço contratado do transportador
    setCabs({ veiculo_id: v.id, placa: v.placa + (v.prefixo ? ' / ' + v.prefixo : ''), contratada: v.fornecedores?.razao || '', capacidade: cub ?? v.cubagem_m3 ?? f.cabecalho?.capacidade ?? '' }) }
  const salvar = async () => { const gravadas = T.grava ? validas.map((l) => T.grava(l, f.cabecalho || {})) : validas
    if (local) { await local.guardar({ dados: { tipo: f.tipo, data: f.data, servico: f.servico, frente: f.frente || null, cabecalho: f.cabecalho || {}, obs: f.obs || null }, linhas: gravadas, fotos: foto ? [foto] : [] }); setSujo(false); return }
    await q(sb.from('fichas').update({ cabecalho: f.cabecalho, frente: f.frente || null, ...(apont ? {} : { item_id: f.item_id || null }), obs: f.obs || null }).eq('id', id))
    // grava as linhas novas antes de apagar as antigas, para nunca ficar sem nada se a conexão cair no meio
    const novas = gravadas.length ? await q(sb.from('ficha_linhas').insert(gravadas.map((d, i) => ({ ficha_id: id, ordem: i + 1, dados: d }))).select('id')) : []
    if (ids.length) await q(sb.from('ficha_linhas').delete().in('id', ids))
    setIds(novas.map((x) => x.id)); setSujo(false)
  }
  const acao = async (conferir) => { if (ocupado) return
    setErr(null); setOcupado(true)
    try { if (edita) await salvar()
      if (local) { onClose(true); return }
      if (conferir) { const semProd = r.qtd == null
        if (!semProd && !(r.qtd > 0)) throw new Error('A quantidade calculada da ficha é zero. Confira as estacas e as dimensões das linhas antes de conferir.')
        // item do contrato medido em m³·km ou t·km: a ficha de viagens lança o momento de transporte
        const itFicha = itens.find((i) => i.id === f.item_id); const porMomento = f.tipo === 'viagens' && itFicha && ['m3km', 'tkm'].includes(unNorm(itFicha.unidade)) && r.momento > 0
        if (!semProd && itFicha && !porMomento && unNorm(itFicha.unidade) !== unNorm(r.un)) throw new Error(`A ficha lança em ${r.un} e o item ${itFicha.codigo} do contrato é medido em ${itFicha.unidade}. Escolha um item da mesma unidade ou deixe a ficha sem item.`)
        const estSel = r.est ? mats.filter(([rot]) => mSel[rot]?.insumo_id && mSel[rot]?.deposito_id) : []
        if (f.tipo === 'pesagem' && (tk.fornecedor_id || tk.insumo_id || tk.deposito_id) && !tkCompleto) throw new Error('Para gerar as entradas por ticket, escolha o fornecedor, o material e o depósito. Para deixar a ficha só como controle, deixe os três em branco.')
        if (r.est && mats.some(([rot]) => !!mSel[rot]?.insumo_id !== !!mSel[rot]?.deposito_id)) throw new Error('Para movimentar o estoque, escolha o insumo e o depósito. Para deixar a ficha só como controle, deixe os dois em branco.')
        if (!(await confirmar(semProd ? (tkCompleto ? `Ao conferir, cada pesagem vira uma entrada por ticket no estoque: ${validas.filter((l) => pesoAp(l) > 0).length} ticket(s), ${num(soma(validas, (l) => Math.max(pesoAp(l), 0)), 2)} t no depósito escolhido. Reabrir a conferência desfaz as entradas.` : estSel.length ? `Ao conferir, ${estSel.map(([rot, v, u]) => `${num(mSel[rot]?.qtd === '' || mSel[rot]?.qtd == null ? v : n(mSel[rot].qtd), 3)} ${u}`).join(' e ')} ${r.est === 'saida' ? 'saem do' : 'entram no'} estoque do depósito escolhido, com esta ficha como origem.` : f.tipo === 'diario_eh' ? 'As horas trabalhadas e paradas de cada equipamento serão lançadas no apontamento de equipamentos desta data.' : f.tipo === 'topografia' ? 'Cada linha com “Serviço liberado” preenchido vira uma liberação de frente para o serviço e a frente desta ficha, na data da ficha.' : 'Esta ficha é só de controle: será marcada como conferida, sem lançamento na produção.') : `Serão lançados ${porMomento ? num(r.momento, 2) + ' ' + itFicha.unidade + ' (momento de transporte)' : num(r.qtd, 4) + ' ' + r.un} na produção de ${dataBR(f.data)}, serviço ${f.servico}.${r.pintura && f.cabecalho?.pintura_servico ? ` Junto vai a pintura de ligação: ${num(r.pintura.area, 2)} m² no serviço ${f.cabecalho.pintura_servico}.` : ''}${avisos.length ? ` Atenção: há ${avisos.length} aviso(s) de conferência nesta ficha.` : ''}`, { titulo: 'Conferir ficha', ok: semProd ? 'Marcar como conferida' : 'Conferir e lançar na produção' }))) return
        const extra = {}
        const mm = mats.map(([rot, v]) => ({ insumo_id: mSel[rot]?.insumo_id || null, deposito_id: mSel[rot]?.deposito_id || null, quantidade: Math.round((mSel[rot]?.qtd === '' || mSel[rot]?.qtd == null ? v : n(mSel[rot].qtd)) * 10000) / 10000 })).filter((x) => x.insumo_id && x.quantidade > 0)
        const movs = r.est ? mm.filter((x) => x.deposito_id).map((x) => ({ ...x, quantidade: r.est === 'saida' ? -x.quantidade : x.quantidade })) : []
        if (r.est) { if (movs.length) extra.estoque = movs } else if (mm.length) extra.materiais = mm
        if (r.momento) extra.momento = Math.round(r.momento * 100) / 100
        const tr = trechosDe(T, f.cabecalho || {}, validas); if (tr.length) extra.trechos = tr
        if (f.cabecalho?.usina_id) extra.usina_id = f.cabecalho.usina_id
        if (tkCompleto) { const semNum = validas.findIndex((l) => pesoAp(l) > 0 && !String(l.nf || '').trim()); if (semNum >= 0) throw new Error(`Linha ${semNum + 1}: informe o número do ticket ou da nota para gerar a entrada no estoque.`)
          extra.ticket_cab = tk; extra.tickets = validas.filter((l) => pesoAp(l) > 0).map((l) => ({ ticket: String(l.nf).trim(), quantidade: Math.round(pesoAp(l) * 10000) / 10000, placa: l.placa || '', motorista: l.motorista || '', obs: l.obs || '' })) }
        if (['fresa', 'reciclagem'].includes(f.tipo) && f.cabecalho?.carga_id) extra.equipamento_id = f.cabecalho.carga_id
        if (r.pintura && f.cabecalho?.pintura_servico) extra.pintura = { servico: f.cabecalho.pintura_servico, item_id: f.cabecalho.pintura_item || '', area: Math.round(r.pintura.area * 10000) / 10000, taxa: r.pintura.taxa,
          litros: Math.round((pint.qtd === '' || pint.qtd == null ? r.pintura.litros : n(pint.qtd)) * 10000) / 10000, insumo_id: pint.insumo_id || '', deposito_id: pint.deposito_id || '',
          trechos: validas.filter((l) => l.estaca_ini !== '' && l.estaca_ini != null).map((l) => ({ lado: l.lado || '', estaca_ini: emEstaca(n(l.estaca_ini)), estaca_fim: emEstaca(nn(l.estaca_fim) ?? n(l.estaca_ini)), largura: nn(l.largura), area: Math.round(ext(l) * n(l.largura) * 10000) / 10000 })) }
        if (f.tipo === 'diario_eh') {   // as horas de cada equipamento vão para o apontamento de equipamentos
          const eqs = await q(sb.from('equipamentos').select('id, codigo').eq('ativo', true)); const g = {}; const semCad = new Set()
          for (const l of validas) { const cod = String(l.equipamento || '').trim().toUpperCase(); const e = eqs.find((x) => x.codigo.toUpperCase() === cod); if (!e) { semCad.add(l.equipamento || '(em branco)'); continue }
            g[e.id] = g[e.id] || { equipamento_id: e.id, horas: 0, paradas: 0, motivo: '' }; const h = horas(l.inicio, l.fim)
            if (l.situacao === 'Parado') { g[e.id].paradas += h; g[e.id].motivo = g[e.id].motivo || l.motivo || '' } else g[e.id].horas += h }
          if (semCad.size) throw new Error(`Equipamento não encontrado no cadastro de frota: ${[...semCad].join(', ')}. Use o código de frota na coluna “Equipamento”.`)
          extra.apontamentos = Object.values(g).map((x) => ({ ...x, horas: Math.round(x.horas * 100) / 100, paradas: Math.round(x.paradas * 100) / 100 }))
        }
        await q(sb.rpc('ficha_conferir_ext', { p_id: id, p_qtd: semProd ? 0 : Math.round(r.qtd * 10000) / 10000, p_unidade: r.un || 'un', p_obs: `Ficha do apontador: ${T.nome}`, p_extra: extra })); avisar(f.tipo === 'diario_eh' ? 'Ficha conferida e horas lançadas nos equipamentos.' : 'Ficha conferida.', 'ok'); await carregar() }
      else avisar('Ficha salva.', 'ok') } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  const reabrir = async () => (await confirmar('A conferência será reaberta e o lançamento desta ficha sai da produção.', { titulo: 'Reabrir conferência', ok: 'Reabrir' })) && tentar(() => q(sb.rpc('ficha_reabrir', { p_id: id })), carregar)
  const excluir = async () => { if (local) return (await confirmar('A ficha guardada neste aparelho será descartada. Ela ainda não foi enviada ao sistema.', { titulo: 'Descartar ficha', ok: 'Descartar' })) && (await local.descartar(), onClose(true))
    const m = await pedirMotivo('Esta ficha será excluída.', 'Excluir ficha'); m && tentar(() => excluirMotivo('fichas', id, m), () => onClose(true)) }
  const tipoInput = (c) => (c.t === 'n' ? 'number' : c.t === 'h' ? 'time' : c.t === 'd' ? 'date' : 'text')
  // a foto do papel fica guardada com a ficha; pode ser anexada mesmo depois de conferida
  const anexar = (arq) => arq && tentar(async () => { if (arq.size > 15 * 1024 * 1024) throw new Error('O arquivo passa de 15 MB.')
    if (local) { setFoto(arq); setSujo(true); return }
    const caminho = `${obra.id}/fichas/${id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`; const { error } = await sb.storage.from('anexos').upload(caminho, arq); if (error) throw new Error(error.message)
    await q(sb.rpc('ficha_anexar', { p_id: id, p_path: caminho })); setF((x) => ({ ...x, anexo_path: caminho })) }, null, local ? 'Foto guardada no aparelho; sobe junto com a ficha.' : 'Ficha em papel anexada.')
  // leitura por foto: os campos lidos entram na ficha para conferência; continuam sem gravar até "Salvar"
  const usarLeitura = async (d, leituraId) => { const cabLido = Object.fromEntries(Object.entries(d.campos || {}).filter(([, v]) => v !== '' && v != null))
    if ((d.linhas || []).length && validas.length && !(await confirmar(`A ficha já tem ${validas.length} linha(s) digitada(s). Elas serão trocadas pelas ${d.linhas.length} linha(s) lidas da foto.`, { titulo: 'Substituir as linhas digitadas?', ok: 'Substituir pelas lidas' }))) return
    setF((x) => ({ ...x, cabecalho: { ...x.cabecalho, ...cabLido } })); if ((d.linhas || []).length) setLs(d.linhas); setSujo(true); setIa(false)
    aplicarLeitura(leituraId, d, 'fichas', id); avisar('Leitura aplicada à ficha. Confira e salve.', 'ok') }
  const verAnexo = () => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(f.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })

  return (
    <Modal titulo={`${T.nome} · ${dataBR(f.data)}`} onClose={() => onClose(true)} largo>
      <div className="linha"><Selo tom={f.conferida ? 'ok' : 'alerta'}>{local ? 'Guardada neste aparelho' : f.conferida ? `Conferida por ${f.conferida_por}` : 'Em digitação'}</Selo><span>{f.servico}</span>{f.producao_id && <Selo tom="azul">lançada na produção</Selo>}
        <button className="sec" onClick={() => imprimirEmBranco(f.tipo, f, obra)}>Imprimir ficha em branco</button></div>
      <div className="form">
        <label><span>Frente / equipe</span><input data-edita disabled={!edita} value={f.frente || ''} onChange={(e) => { setF({ ...f, frente: e.target.value }); setSujo(true) }} /></label>
        {!apont && <label><span>Item do contrato</span><select data-edita disabled={!edita} value={f.item_id || ''} onChange={(e) => { setF({ ...f, item_id: e.target.value }); setSujo(true) }}><option value="">—</option>{itens.map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></label>}
        {f.tipo === 'viagens' && <label><span>Veículo cadastrado (carreteiro)</span><select data-edita disabled={!edita} value={f.cabecalho?.veiculo_id || ''} aria-label="Veículo cadastrado"
          onChange={(e) => escolherVeiculo(e.target.value)}>
          <option value="">(digitar placa, contratada e capacidade)</option>{veiculos.map((v) => <option key={v.id} value={v.id}>{v.placa}{v.prefixo ? ' / ' + v.prefixo : ''} · {v.fornecedores?.razao} · {v.cubagem_m3 || '?'} m³</option>)}</select>
          <small>Escolhendo o veículo, a placa, a contratada e o volume vêm do cadastro (Cadastros → Fornecedores → Veículos de terceiros). O volume é o da cubagem em vigor na data da ficha.</small></label>}
        {f.tipo === 'viagens' && <label><span>Origem cadastrada (jazida, caixa de empréstimo, areal)</span><select data-edita disabled={!edita} value={f.cabecalho?.origem_id || ''} aria-label="Origem cadastrada" onChange={(e) => escolherOrigem(e.target.value)}>
          <option value="">(digitar a origem e a estaca)</option>{origens.map((d) => <option key={d.id} value={d.id}>{d.nome} · {d.tipo}</option>)}</select><small>Traz o nome, a estaca e o afastamento do depósito na data da ficha (Materiais e estoque → Depósitos).</small></label>}
        {['viagens', 'bota_dentro', 'fresa', 'reciclagem'].includes(f.tipo) && <label><span>{f.tipo === 'reciclagem' ? 'Recicladora (equipamento cadastrado na frota)' : 'Equipamento cadastrado na frota'}</span><select data-edita disabled={!edita} value={f.cabecalho?.carga_id || ''} aria-label="Equipamento cadastrado"
          onChange={(e) => { const x = equipamentos.find((y) => y.id === e.target.value); setCabs({ carga_id: x?.id || '', ...(x ? { [['fresa', 'reciclagem'].includes(f.tipo) ? 'equipamento' : 'carga']: x.codigo } : {}) }) }}>
          <option value="">{f.tipo === 'reciclagem' ? '—' : '(digitar)'}</option>{equipamentos.map((x) => <option key={x.id} value={x.id}>{x.codigo} · {x.descricao}</option>)}</select>{['fresa', 'reciclagem'].includes(f.tipo) && <small>O equipamento vai para a produção e alimenta o pagamento por produção do contrato dele (Terceiros).</small>}</label>}
        {f.tipo === 'aplicacao' && <>
          <label><span>Usina de origem da massa</span><select data-edita disabled={!edita} value={f.cabecalho?.usina_id || ''} aria-label="Usina" onChange={(e) => escolherUsina(e.target.value)}>
            <option value="">—</option>{depositos.filter((d) => d.tipo === 'Usina' && d.ativo !== false).map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select><small>Usina cadastrada em Materiais e estoque → Depósitos, com o traço e a densidade da massa. A estaca de acesso e o afastamento vêm do cadastro: com eles, cada carga ganha a distância e o momento de transporte.</small></label>
          {!apont && <><label><span>Serviço da pintura de ligação (lançada junto)</span><select data-edita disabled={!edita} value={f.cabecalho?.pintura_servico || ''} aria-label="Serviço da pintura" onChange={(e) => setCab('pintura_servico', e.target.value)}><option value="">(não lançar a pintura)</option>{servicos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nome}</option>)}</select></label>
          <label><span>Item do contrato da pintura</span><select data-edita disabled={!edita} value={f.cabecalho?.pintura_item || ''} aria-label="Item da pintura" onChange={(e) => setCab('pintura_item', e.target.value)}><option value="">—</option>{itens.filter((i) => unNorm(i.unidade) === 'm2').map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></label></>}</>}
        {T.cab.map((c) => <label key={c.k}><span>{rotulo(c.l)}</span>{c.op
          ? <select data-edita disabled={!edita} value={f.cabecalho?.[c.k] ?? ''} onChange={(e) => setCab(c.k, e.target.value)} aria-label={c.l}>{c.op.map((o) => <option key={o}>{o}</option>)}</select>
          : <input data-edita type={tipoInput(c)} step="any" disabled={!edita} value={f.cabecalho?.[c.k] ?? ''} onChange={(e) => setCab(c.k, e.target.value)} />}{c.d && <small>{c.d}</small>}</label>)}
      </div>
      <div className="rolagem"><table className="ficha">
        <thead><tr><th>Nº</th>{T.lin.map((c) => <th key={c.k}>{rotulo(c.l)}</th>)}{lcs.map(([l]) => <th key={l} className="dir">{l}</th>)}<th /></tr></thead>
        <tbody>{ls.map((l, i) => <tr key={i}><td>{i + 1}</td>
          {T.lin.map((c, j) => <td key={c.k}>{c.op
            ? <select data-edita disabled={!edita} value={l[c.k] ?? ''} onChange={(e) => setL(i, c.k, e.target.value)} aria-label={`${rotulo(c.l)} linha ${i + 1}`}><option value="">—</option>{c.op.map((o) => <option key={o}>{o}</option>)}</select>
            : <input data-edita type={tipoInput(c)} step="any" disabled={!edita} value={l[c.k] ?? ''} onChange={(e) => setL(i, c.k, e.target.value)} aria-label={`${rotulo(c.l)} linha ${i + 1}`} style={{ textAlign: c.t === 'n' ? 'right' : 'left' }}
              onKeyDown={(e) => { if (e.key === 'Enter' && i === ls.length - 1 && j === T.lin.length - 1) { e.preventDefault(); setLs([...ls, {}]) } }} />}</td>)}
          {lcs.map(([lb, fn, al, _se, casas]) => <td key={lb} className={'dir' + (al && al(l, i, ls, f.cabecalho || {}) ? ' neg' : '')} title={al && al(l, i, ls, f.cabecalho || {}) ? 'Fora da tolerância do projeto' : undefined}>{num(fn(l, i, ls, f.cabecalho || {}, ctx), casas ?? 3)}</td>)}
          <td>{edita && ls.length > 1 && <button data-grava className="link perigo" aria-label={'Remover linha ' + (i + 1)} onClick={() => { setLs(ls.filter((_, j) => j !== i)); setSujo(true) }}>✕</button>}</td></tr>)}</tbody>
      </table></div>
      <div className="form"><label className="cheio"><span>Observações do apontador (chuva, parada, retrabalho, motivo de baixa produção)</span><textarea data-edita disabled={!edita} value={f.obs || ''} onChange={(e) => { setF({ ...f, obs: e.target.value }); setSujo(true) }} /></label>
        <label><span>Foto ou PDF da ficha em papel {f.anexo_path ? '· já anexada' : ''}{local && foto ? `· ${foto.nome || foto.name} guardada no aparelho` : ''}</span><input type="file" accept=".pdf,image/*" onChange={(e) => anexar(e.target.files[0])} aria-label="Foto da ficha" /></label>
        {f.anexo_path && <div className="linha" style={{ alignSelf: 'end' }}><button type="button" className="sec" onClick={verAnexo}>Abrir a ficha anexada</button>
          {edita && ligada('recurso:leitura_foto') && <button data-grava type="button" className="sec" onClick={() => setIa(true)} title="Lê a foto anexada e preenche a ficha para você conferir">Ler a foto e preencher</button>}</div>}</div>
      {ia && <LeituraIA tipo="ficha" subtipo={T.nome} titulo={`Leitura da foto · ${T.nome}`} campos={T.cab.map(({ k, l, t, op }) => ({ k, l: rotulo(l), t, op }))} linhas={T.lin.map(({ k, l, t, op }) => ({ k, l: rotulo(l), t, op }))} caminho={f.anexo_path} onUsar={usarLeitura} onClose={() => setIa(false)} />}
      {edita && <div><button data-grava className="sec" onClick={() => setLs([...ls, {}])}>+ Linha</button> <small className="nota">Enter no último campo abre a próxima linha.</small></div>}
      <div className="cartoes">{r.res.map(([l, v, u]) => <div className="kpi" key={l}><span>{l}</span><b>{num(v, 3)}</b><small>{u}</small></div>)}</div>
      {pv && <p className="nota"><b>Valor das viagens: {valorViagens == null ? 'pago por ' + pv.unidade : brl(valorViagens)}</b>{valorViagens != null && (pv.modalidade === 'viagem' ? ` = ${validas.length} viagem(ns) × ${brl(pv.preco)}` : ` = ${num(r.momento || 0, 2)} m³·km × ${brl(pv.preco)} por ${pv.unidade}`)}{valorViagens == null && ` (${brl(pv.preco)} por ${pv.unidade}); o valor entra pela medição do terceiro`}. Preço: {pv.origem}.</p>}
      {r.alerta && <p className="erro">{r.alerta}</p>}
      {avisos.length > 0 && <div className="aviso"><b>Conferência da ficha</b><ul style={{ margin: '6px 0 0 18px' }}>{avisos.map((a, i) => <li key={i}>{a}</li>)}</ul></div>}
      {f.tipo === 'aplicacao' && r.pintura && <section className="bloco"><div className="bloco-topo"><h3>Pintura de ligação lançada junto</h3></div>
        <p className="nota">Ligante = área × taxa do laboratório = {num(r.pintura.litros, 2)} L. {f.cabecalho?.pintura_servico ? `Ao conferir, ${num(r.pintura.area, 2)} m² entram na produção do serviço ${f.cabecalho.pintura_servico}; com insumo e depósito, o ligante baixa do estoque.` : 'Escolha o serviço da pintura de ligação no cabeçalho para lançar a pintura junto com o asfalto.'}</p>
        <div className="form"><label><span>Ligante (insumo)</span><select data-edita disabled={!edita} value={pint.insumo_id || ''} onChange={(e) => setCab('_pint', { ...pint, insumo_id: e.target.value })} aria-label="Insumo da pintura"><option value="">(não lançar o material)</option>{insServ.map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></label>
          <label><span>Quantidade a baixar (L)</span><input data-edita type="number" step="any" disabled={!edita} value={pint.qtd ?? ''} placeholder={String(Math.round(r.pintura.litros * 100) / 100)} onChange={(e) => setCab('_pint', { ...pint, qtd: e.target.value })} aria-label="Litros da pintura" /></label>
          <label><span>Depósito</span><select data-edita disabled={!edita} value={pint.deposito_id || ''} onChange={(e) => setCab('_pint', { ...pint, deposito_id: e.target.value })} aria-label="Depósito da pintura"><option value="">(sem baixa de estoque)</option>{depositos.map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select></label></div></section>}
      {mats.length > 0 && (r.qtd != null || r.est) && <section className="bloco"><div className="bloco-topo"><h3>{r.est === 'saida' ? 'Saída do estoque' : r.est === 'entrada' ? 'Entrada no estoque' : 'Materiais consumidos'}</h3></div>
        <p className="nota">{r.est ? `Escolha o insumo do cadastro e o depósito: ao conferir, a quantidade ${r.est === 'saida' ? 'sai do' : 'entra no'} estoque, com esta ficha como origem, e reabrir a conferência desfaz o movimento. A quantidade deve estar na unidade de consumo do insumo. Sem insumo e depósito, a ficha fica só como controle.` : 'Escolha o insumo do cadastro para cada material. Com o depósito informado, a quantidade baixa do estoque ao conferir; o consumo entra no comparativo plano × campo. A quantidade deve estar na unidade de consumo do insumo. Sem insumo, o material fica só na ficha.'}{ctx.mats.length > 0 && <> A lista mostra {todosIns ? 'todos os insumos' : 'só os materiais do serviço ' + f.servico}. <button className="link" onClick={() => setTodosIns(!todosIns)}>{todosIns ? 'Mostrar só os do serviço' : 'Mostrar todos'}</button></>}</p>
        <table><thead><tr><th>Material da ficha</th><th className="dir">Na ficha</th><th>Insumo</th><th className="dir">{r.est === 'entrada' ? 'Quantidade a entrar' : 'Quantidade a baixar'}</th><th>Depósito</th></tr></thead>
          <tbody>{mats.map(([rot, v, u]) => { const ins = insumos.find((i) => i.id === mSel[rot]?.insumo_id); return <tr key={rot}><td>{rot}</td><td className="dir">{num(v, 3)} {u}</td>
            <td><select data-edita disabled={!edita} value={mSel[rot]?.insumo_id || ''} onChange={(e) => setMat(rot, 'insumo_id', e.target.value)} aria-label={`Insumo de ${rot}`}><option value="">(não lançar)</option>{insServ.map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></td>
            <td className="dir"><input data-edita type="number" step="any" disabled={!edita} style={{ width: 110, textAlign: 'right' }} value={mSel[rot]?.qtd ?? ''} placeholder={String(Math.round(v * 1000) / 1000)} onChange={(e) => setMat(rot, 'qtd', e.target.value)} aria-label={`Quantidade de ${rot}`} /> {ins ? ins.unidade_consumo || ins.unidade : ''}</td>
            <td><select data-edita disabled={!edita} value={mSel[rot]?.deposito_id || ''} onChange={(e) => setMat(rot, 'deposito_id', e.target.value)} aria-label={`Depósito de ${rot}`}><option value="">{r.est ? '(não movimentar o estoque)' : '(sem baixa de estoque)'}</option>{depositos.map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select></td></tr> })}</tbody></table></section>}
      {f.tipo === 'pesagem' && !apont && <section className="bloco"><div className="bloco-topo"><h3>Entrada no estoque por ticket</h3></div>
        <p className="nota">Com o fornecedor, o material e o depósito escolhidos, cada pesagem desta ficha vira uma entrada por ticket ao conferir (Materiais e estoque → Entradas por ticket), pelo peso que ficou na obra: líquido menos o retorno, em toneladas. Os tickets depois são juntados à nota fiscal do fornecedor. Em branco, a ficha fica só como controle.</p>
        <div className="form"><label><span>Fornecedor</span><select data-edita disabled={!edita} value={tk.fornecedor_id || ''} onChange={(e) => setCab('_tk', { ...tk, fornecedor_id: e.target.value })} aria-label="Fornecedor dos tickets"><option value="">(não gerar entradas)</option>{ctx.forn.map((x) => <option key={x.id} value={x.id}>{x.razao}</option>)}</select></label>
          <label><span>Material (insumo controlado em estoque)</span><select data-edita disabled={!edita} value={tk.insumo_id || ''} onChange={(e) => setCab('_tk', { ...tk, insumo_id: e.target.value })} aria-label="Material dos tickets"><option value="">—</option>{insumos.filter((i) => i.estoque !== false).map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></label>
          <label><span>Depósito de destino</span><select data-edita disabled={!edita} value={tk.deposito_id || ''} onChange={(e) => setCab('_tk', { ...tk, deposito_id: e.target.value })} aria-label="Depósito dos tickets"><option value="">—</option>{depositos.filter((d) => d.ativo !== false).map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select></label></div></section>}
      <Erro msg={err} />
      <div className="form-acoes">
        {local ? <><button data-grava className="link perigo" onClick={excluir}>Descartar</button><button data-grava disabled={ocupado} onClick={() => acao(false)}>Guardar no aparelho e enviar</button></>
          : edita ? <><button data-grava className="link perigo" onClick={excluir}>Excluir ficha</button><button data-grava className="sec" disabled={ocupado} onClick={() => acao(false)}>{sujo ? 'Salvar' : 'Salvo'}</button>
          {!apont && <button data-grava disabled={ocupado || !validas.length} onClick={() => acao(true)}>{r.qtd == null ? 'Marcar como conferida' : 'Conferir e lançar na produção'}</button>}</>
          : !apont && <button data-grava className="sec" onClick={reabrir}>Reabrir conferência</button>}</div>
    </Modal>
  )
}

export default function Fichas() {
  const { obra, servicos, eh, campo, regra } = useApp()
  defTolLig(regra ? regra('ligante_tolerancia_pct', 10) : 10)
  const apont = eh('apontador')
  defEstaca(obra.estaca_m, obra.localiza_por)
  const [ed, setEd] = useState(null); const [filtro, setFiltro] = useState(''); const abas = abasDe('fichas'); const [abaEsc, setAba] = useState('fichas'); const aba = abaValida(abas, abaEsc); const [mes, setMes] = useState(hojeISO().slice(0, 7))
  const { dados: car } = useDados(async () => (aba === 'car' ? q(sb.rpc('carreteiros_resumo', { p_obra: obra.id, p_ini: mes + '-01', p_fim: fimDoMes(mes + '-01') })) : null), [obra.id, aba, mes])
  const { dados: rel } = useDados(async () => (aba === 'car' ? q(sb.rpc('viagens_relatorio', { p_obra: obra.id, p_ini: mes + '-01', p_fim: fimDoMes(mes + '-01') })) : null), [obra.id, aba, mes])
  const { dados, erro, recarregar } = useDados(async () => {
    // apontador: cadastros vêm do contexto de campo, sem contrato nem preços
    if (apont) return { fichas: await q(sb.from('fichas').select('*, ficha_linhas(dados, ordem)').eq('obra_id', obra.id).order('data', { ascending: false }).limit(400)), itens: [], insumos: campo?.insumos || [],
      depositos: (campo?.depositos || []).filter((d) => d.obra_id === obra.id), veiculos: campo?.veiculos || [], equipamentos: (campo?.equipamentos || []).filter((e) => e.obra_id === obra.id) }
    const [fichas, itens, insumos, depositos, veiculos, equipamentos] = await Promise.all([q(sb.from('fichas').select('*, ficha_linhas(dados, ordem)').eq('obra_id', obra.id).order('data', { ascending: false }).limit(400)), q(sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo')),
      q(sb.from('insumos').select('id, codigo, descricao, unidade, unidade_consumo, estoque').order('codigo')), q(sb.from('depositos').select('id, nome, tipo, estaca, afastamento_m, densidade, ativo').eq('obra_id', obra.id).order('nome')),
      q(sb.from('veiculos_terceiros').select('id, placa, prefixo, cubagem_m3, fornecedores(razao)').eq('ativo', true).order('placa')).catch(() => []),
      sb.from('equipamentos').select('id, codigo, descricao').eq('obra_id', obra.id).eq('ativo', true).order('codigo').then((x) => x.data || [])])
    return { fichas, itens, insumos, depositos, veiculos, equipamentos }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const nova = async (soImprimir) => { const r = await perguntar(soImprimir ? 'Imprimir ficha em branco' : 'Nova ficha', [{ k: 'tipo', label: 'Ficha', req: true, options: Object.entries(TIPOS).map(([v, t]) => ({ v, l: t.nome })) }, { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() },
      { k: 'servico', label: 'Serviço', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) }, { k: 'frente', label: 'Frente / equipe' }], { msg: soImprimir ? 'A folha sai com obra, serviço, data e frente já preenchidos, na mesma ordem de colunas da tela de digitação.' : 'Digite na mesma ordem do papel. Ao conferir, a quantidade do dia vai para a produção.', ok: soImprimir ? 'Imprimir' : 'Abrir ficha' })
    if (!r) return
    if (soImprimir) return imprimirEmBranco(r.tipo, { data: r.data, servico: r.servico, frente: r.frente, cabecalho: {} }, obra)
    const cab = cabPadrao(r.tipo)
    // parâmetros técnicos do planejamento aprovado do ano viram o padrão da ficha
    const pp = apont ? (await sb.rpc('campo_parametros', { p_obra: obra.id, p_data: r.data })).data || {}
      : (await sb.from('planejamentos').select('parametros').eq('obra_id', obra.id).eq('ano', Number(r.data.slice(0, 4))).eq('status', 'aprovado').order('versao', { ascending: false }).limit(1)).data?.[0]?.parametros || {}
    aplicarParametros(r.tipo, cab, pp)
    // densidade do CBUQ com vigência (Cadastros → Parâmetros com vigência) tem prioridade sobre a do plano
    if (r.tipo === 'aplicacao' && !apont) { const d = (await sb.rpc('parametro_vigente', { p_obra: obra.id, p_chave: 'densidade_cbuq', p_data: r.data })).data; if (d != null) cab.densidade = Number(d) }
    tentar(async () => setEd((await q(sb.from('fichas').insert({ obra_id: obra.id, tipo: r.tipo, data: r.data, servico: r.servico, frente: r.frente || null, cabecalho: cab }).select().single())).id), recarregar) }
  const lista = dados.fichas.filter((f) => !filtro || f.tipo === filtro)
  return (<>
    {!apont && <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>}
    {aba === 'car' && <section className="bloco"><div className="bloco-topo"><h3>Carreteiros de {mes}: viagens para pagamento</h3><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês dos carreteiros" /></div>
      <p className="nota">Soma das fichas de viagens conferidas no mês, por contratada e placa. Veículo cadastrado é pago pela sua modalidade (viagem, diária, hora ou momento de transporte); sem cadastro, vale o preço por m³·km (ou t·km) do fornecedor com o mesmo nome da contratada. Na medição do contrato do transportador (tela Terceiros), “Sugerir pelas viagens e produção” traz estas quantidades.</p>
      <div className="rolagem"><table><thead><tr><th>Contratada</th><th>Placa</th><th className="dir">Viagens</th><th className="dir">Volume (m³)</th><th className="dir">Momento de transporte</th><th className="dir">Dias</th><th className="dir">Horas</th><th className="dir">Preço</th><th className="dir">Valor</th></tr></thead>
        <tbody>{(car || []).map((c) => <tr key={c.contratada + c.placa}><td>{c.contratada}{!c.fornecedor_id && <> <Selo tom="alerta">sem cadastro de fornecedor</Selo></>}{!c.veiculo_id && c.fornecedor_id && <> <Selo>placa sem cadastro de veículo</Selo></>}</td><td>{c.placa}</td><td className="dir">{c.viagens}</td><td className="dir">{num(c.volume)}</td><td className="dir">{num(c.momento)}</td><td className="dir">{c.dias}</td><td className="dir">{Number(c.horas) ? num(c.horas) : ''}</td><td className="dir">{Number(c.preco_km) ? `${num(c.preco_km, 4)} / ${c.unidade || 'm³·km'}` : '—'}</td><td className="dir"><b>{c.valor ? num(c.valor) : '—'}</b></td></tr>)}
          {car && !car.length && <tr><td colSpan="9" className="vazio">Nenhuma ficha de viagens conferida neste mês.</td></tr>}
          {car && car.length > 0 && <tr className="total"><td colSpan="2">Total</td><td className="dir">{soma(car, (c) => c.viagens)}</td><td className="dir">{num(soma(car, (c) => c.volume))}</td><td className="dir">{num(soma(car, (c) => c.momento))}</td><td /><td /><td /><td className="dir">{num(soma(car, (c) => c.valor))}</td></tr>}</tbody></table></div>
      {[['destino', 'Por cascalheira, jazida ou destino'], ['carga', 'Por equipamento de carga (escavadeira)'], ['massa', 'Transporte de massa (tickets da usina), por faixa']].map(([g, tit]) => { const ls = (rel || []).filter((x) => x.grupo === g); return ls.length > 0 && <div key={g}><h4 style={{ margin: '16px 0 6px' }}>{tit}</h4>
        <div className="rolagem"><table><thead><tr><th>{g === 'destino' ? 'Destino' : g === 'massa' ? 'Faixa' : 'Equipamento de carga'}</th>{g === 'destino' && <th>Material</th>}<th className="dir">Fichas</th><th className="dir">{g === 'massa' ? 'Tickets' : 'Viagens'}</th><th className="dir">{g === 'massa' ? 'Toneladas' : 'Volume (m³)'}</th><th className="dir">Momento de transporte{g === 'massa' ? ' (t·km)' : ''}</th>{g === 'carga' && <><th className="dir">Horas de carga</th><th className="dir">m³/h</th></>}</tr></thead>
          <tbody>{ls.map((x) => <tr key={x.nome}><td>{x.nome}</td>{g === 'destino' && <td>{x.material || '—'}</td>}<td className="dir">{x.fichas}</td><td className="dir">{x.viagens}</td><td className="dir">{num(x.volume)}</td><td className="dir">{num(x.momento)}</td>{g === 'carga' && <><td className="dir">{Number(x.horas_carga) ? num(x.horas_carga) : '—'}</td><td className="dir">{x.m3_hora != null ? num(x.m3_hora) : '—'}</td></>}</tr>)}</tbody></table></div></div> })}
    </section>}
    {aba === 'fichas' && <section className="bloco">
      <div className="bloco-topo"><h3>Fichas do apontador de {obra.codigo}</h3>
        <select value={filtro} onChange={(e) => setFiltro(e.target.value)} aria-label="Tipo de ficha"><option value="">Todas as fichas</option>{Object.entries(TIPOS).map(([v, t]) => <option key={v} value={v}>{t.nome}</option>)}</select>
        <button className="sec" onClick={() => nova(true)}>Imprimir ficha em branco</button><button data-grava onClick={() => nova(false)}>+ Nova ficha</button></div>
      <p className="nota">{apont ? 'Digite a ficha do dia na mesma ordem do papel, ou anexe a foto e use “Ler a foto e preencher”. O controller confere e lança na produção; depois de conferida, a ficha não pode mais ser alterada por aqui. ' : 'O apontador preenche em papel no campo e entrega no fim do dia; o controller digita aqui no mesmo dia (ou o próprio apontador digita, com o perfil Apontador). '}Cada ficha calcula o seu resumo (volume, momento de transporte, toneladas, espessura, taxa) e, ao ser conferida, lança na produção diária a quantidade e o trecho de cada linha (estacas, lado, largura).</p>
      <div className="rolagem"><table>
        <thead><tr><th>Data</th><th>Ficha</th><th>Serviço</th><th>Frente</th><th className="dir">Linhas</th><th>Resumo</th><th>Situação</th><th>Digitada por</th><th /></tr></thead>
        <tbody>{lista.map((f) => { const T = TIPOS[f.tipo]; const r = T ? T.calc(f.cabecalho || {}, [...f.ficha_linhas].sort((a, b) => a.ordem - b.ordem).map((l) => l.dados)) : { res: [] }
          return <tr key={f.id} className="clicavel" onClick={() => setEd(f.id)}><td>{dataBR(f.data)}</td><td>{T?.nome || f.tipo}</td><td>{f.servico}</td><td>{f.frente || '—'}</td><td className="dir">{f.ficha_linhas.length}</td>
            <td>{r.res.slice(-2).map(([l, v, u]) => `${l}: ${num(v, 2)} ${u}`).join(' · ')}{r.alerta && <> <Selo tom="ruim">fora da tolerância</Selo></>}</td>
            <td><Selo tom={f.conferida ? 'ok' : 'alerta'}>{f.conferida ? 'Conferida' : 'Em digitação'}</Selo></td><td>{f.criado_por}</td><td className="acoes">Abrir</td></tr> })}
          {!lista.length && <tr><td colSpan="9" className="vazio">Nenhuma ficha digitada.</td></tr>}</tbody>
      </table></div>
      {ed && <Editor id={ed} itens={dados.itens} insumos={dados.insumos} depositos={dados.depositos} veiculos={dados.veiculos} equipamentos={dados.equipamentos} onClose={() => { setEd(null); recarregar() }} />}
    </section>}
  </>)
}
