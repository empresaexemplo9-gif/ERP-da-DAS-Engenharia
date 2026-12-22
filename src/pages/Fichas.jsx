import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, Carregando, Selo, num, dataBR, hojeISO, soma, tentar, avisar, confirmar, perguntar, fimDoMes } from '../lib/util'
import { useApp } from '../App'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'

const n = (v) => { const x = Number(String(v ?? '').replace(',', '.')); return Number.isFinite(x) ? x : 0 }
// comprimento da estaca da obra (padrão 20 m); definido pela tela ao abrir, a partir do cadastro da obra
let EST_M = 20
export const defEstaca = (m) => { EST_M = Number(m) > 0 ? Number(m) : 20 }
const ext = (l) => Math.abs(n(l.estaca_fim) - n(l.estaca_ini)) * EST_M           // 1 estaca = 20 m; o trecho pode ser digitado em estaca decrescente
const unNorm = (u) => String(u || '').toLowerCase().replace(/²/g, '2').replace(/³/g, '3').replace(/[^a-z0-9]/g, '')
const horas = (a, b) => { if (!a || !b) return 0; const [h1, m1] = a.split(':').map(Number), [h2, m2] = b.split(':').map(Number); let d = h2 * 60 + m2 - h1 * 60 - m1; if (d < 0) d += 1440; return d / 60 }
const E = [{ k: 'estaca_ini', l: 'Estaca inicial', t: 'n' }, { k: 'estaca_fim', l: 'Estaca final', t: 'n' }]

// Cada tipo: campos do cabeçalho, campos da linha (na ordem do papel), colunas calculadas por linha e o resumo da ficha.
// "qtd" é o que vai para a produção ao conferir (null = ficha só de controle).
// viagens do trecho de BGS: o número informado ou, em branco, a contagem dos horários anotados
const vg = (l) => n(l.viagens) || (String(l.horarios || '').match(/\d{1,2}[:h]\d{2}/g) || []).length
export const TIPOS = {
  viagens: { nome: 'Viagens de caminhão (terraplenagem, cascalho)', linhasPapel: 21, assin: ['Rubrica na saída', 'Rubrica na chegada'],
    cab: [{ k: 'local', l: 'Local / trecho' }, { k: 'lado', l: 'Lado' }, { k: 'carga', l: 'Equipamento de carga (escavadeira)' }, { k: 'h_carga', l: 'Horas do equipamento de carga', t: 'n' }, { k: 'destino', l: 'Jazida / cascalheira / destino' }, { k: 'material', l: 'Material' }, { k: 'placa', l: 'Placa / prefixo' }, { k: 'contratada', l: 'Contratada' }, { k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }, { k: 'h_trab', l: 'Horas trabalhadas do caminhão (pagamento por hora)', t: 'n' }, { k: 'estaca_origem', l: 'Estaca da jazida / origem', t: 'n' }, { k: 'dmt', l: 'DMT informada (km)', t: 'n', d: 'Em branco: calcula pela estaca de origem e de descarga.' }, { k: 'dt_min', l: 'DT mínimo (km)', t: 'n' }],
    lin: [{ k: 'saida', l: 'Saída', t: 'h' }, { k: 'chegada', l: 'Chegada', t: 'h' }, { k: 'material', l: 'Material' }, { k: 'origem', l: 'Origem (estaca)', t: 'n' }, { k: 'estaca', l: 'Descarga (estaca)', t: 'n' }],
    calc: (c, ls) => { const v = ls.length, vol = v * n(c.capacidade); const tem = (x) => x !== '' && x != null; const org = (l) => (tem(l.origem) ? l.origem : c.estaca_origem)   // a origem da viagem vale sobre a do cabeçalho
      const dist = ls.filter((l) => tem(l.estaca) && tem(org(l))).map((l) => Math.abs(n(l.estaca) - n(org(l))) * EST_M / 1000)
      const dmt = Math.max(n(c.dmt) || (dist.length ? soma(dist, (x) => x) / dist.length : 0), n(c.dt_min))
      return { res: [['Viagens', v, ''], ['Volume (viagens × capacidade)', vol, 'm³'], ['DMT', dmt, 'km'], ['Momento de transporte', vol * dmt, 'm³·km'], ...(n(c.h_carga) ? [['Produção do equipamento de carga', vol / n(c.h_carga), 'm³/h']] : [])], qtd: vol, un: 'm³', momento: vol * dmt } } },
  usina: { nome: 'Usina: tickets de pesagem de massa', linhasPapel: 25,
    cab: [{ k: 'faixa', l: 'Faixa do CBUQ' }, { k: 'cap', l: 'CAP consumido no dia (t)', t: 'n' }, { k: 'teor_projeto', l: 'Teor de CAP de projeto (%)', t: 'n' }, { k: 'agregados', l: 'Agregados consumidos (t)', t: 'n' }, { k: 'oleo', l: 'Óleo de queima (L)', t: 'n' }, { k: 'rejeito', l: 'Rejeito (t)', t: 'n' }, { k: 'dmt', l: 'Distância usina → aplicação (km)', t: 'n', d: 'Para o momento de transporte da massa (t·km) dos caminhões de terceiros.' }],
    lin: [{ k: 'ticket', l: 'Nº do ticket' }, { k: 'placa', l: 'Placa' }, { k: 'faixa', l: 'Faixa' }, { k: 'hora', l: 'Hora de saída', t: 'h' }, { k: 'bruto', l: 'Bruto (t)', t: 'n' }, { k: 'tara', l: 'Tara (t)', t: 'n' }, { k: 'temp', l: 'Temperatura (°C)', t: 'n' }],
    lc: [['Líquido (t)', (l) => n(l.bruto) - n(l.tara)], ['Acumulado (t)', (l, i, ls) => soma(ls.slice(0, i + 1), (x) => n(x.bruto) - n(x.tara))]],
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.bruto) - n(l.tara)); const usinado = t + n(c.rejeito); const teor = usinado && n(c.cap) ? n(c.cap) / usinado * 100 : 0
      return { mat: [['CAP', n(c.cap), 't'], ['Agregados', n(c.agregados), 't'], ['Óleo de queima', n(c.oleo), 'L']], res: [['Tickets', ls.length, ''], ['Toneladas produzidas no dia', t, 't'], ...(() => { const g = {}; for (const l of ls) { const f = String(l.faixa || c.faixa || '').trim(); if (f) g[f] = (g[f] || 0) + n(l.bruto) - n(l.tara) } return Object.keys(g).length > 1 ? Object.entries(g).map(([f, v]) => ['Faixa ' + f, v, 't']) : [] })(), ...(n(c.rejeito) ? [['Rejeito', n(c.rejeito), 't']] : []), ...(teor ? [['Teor de CAP real', teor, '%']] : []), ...(n(c.oleo) && usinado ? [['Óleo de queima', n(c.oleo) / usinado, 'L/t']] : []), ...(n(c.dmt) ? [['Momento de transporte da massa', t * n(c.dmt), 't·km']] : [])], qtd: t, un: 't',
        alerta: teor && n(c.teor_projeto) && Math.abs(teor - n(c.teor_projeto)) > 0.3 ? `Teor de CAP de ${num(teor)}% fora do projeto (${num(c.teor_projeto)}% ± 0,3).` : null } } },
  aplicacao: { nome: 'Aplicação de CBUQ', linhasPapel: 20,
    cab: [{ k: 'densidade', l: 'Densidade (t/m³)', t: 'n', def: 2.375 }, { k: 'esp_projeto', l: 'Espessura de projeto (cm)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (cm)', t: 'n', def: 0.5 }],
    lin: [{ k: 'ticket', l: 'Ticket' }, { k: 'placa', l: 'Placa' }, { k: 'peso', l: 'Peso (t)', t: 'n' }, ...E, { k: 'largura', l: 'Largura (m)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Espessura (cm)', (l, _i, _ls, c) => (ext(l) * n(l.largura) && n(c.densidade) ? n(l.peso) / (ext(l) * n(l.largura)) / n(c.densidade) * 100 : 0)]],
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.peso)), a = soma(ls, (l) => ext(l) * n(l.largura)); const esp = a && n(c.densidade) ? t / a / n(c.densidade) * 100 : 0; const fora = n(c.esp_projeto) && esp && Math.abs(esp - n(c.esp_projeto)) > n(c.tolerancia)
      return { res: [['Toneladas aplicadas', t, 't'], ['Área aplicada', a, 'm²'], ['Taxa de aplicação', a ? t * 1000 / a : 0, 'kg/m²'], ['Espessura média', esp, 'cm']], qtd: t, un: 't', alerta: fora ? `Espessura média de ${num(esp)} cm fora da tolerância (projeto ${num(c.esp_projeto)} ± ${num(c.tolerancia)} cm).` : null } } },
  taxas: { nome: 'Taxas por bandeja (ligante ou agregado)', linhasPapel: 15,
    cab: [{ k: 'material', l: 'Material' }, { k: 'taxa_projeto', l: 'Taxa de projeto (kg/m²)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (kg/m²)', t: 'n' }],
    lin: [{ k: 'local', l: 'Estaca / local' }, { k: 'bruto', l: 'Peso bruto (kg)', t: 'n' }, { k: 'bandeja', l: 'Peso da bandeja (kg)', t: 'n' }, { k: 'area', l: 'Área da bandeja (m²)', t: 'n' }],
    lc: [['Taxa (kg/m²)', (l) => (n(l.area) ? (n(l.bruto) - n(l.bandeja)) / n(l.area) : 0)]],
    calc: (c, ls) => { const tx = ls.filter((l) => n(l.area)).map((l) => (n(l.bruto) - n(l.bandeja)) / n(l.area)); const m = tx.length ? soma(tx, (x) => x) / tx.length : 0; const fora = n(c.taxa_projeto) && m && n(c.tolerancia) && Math.abs(m - n(c.taxa_projeto)) > n(c.tolerancia)
      return { res: [['Determinações', tx.length, ''], ['Taxa média', m, 'kg/m²'], ['Diferença para o projeto', n(c.taxa_projeto) ? m - n(c.taxa_projeto) : 0, 'kg/m²']], qtd: null, alerta: fora ? `Taxa média de ${num(m)} kg/m² fora da tolerância do projeto (${num(c.taxa_projeto)} ± ${num(c.tolerancia)}).` : null } } },
  tsd: { nome: 'TSD / TSS', linhasPapel: 15, cab: [{ k: 'taxa_brita', l: 'Taxa de brita de projeto (kg/m²)', t: 'n' }, { k: 'taxa_emulsao', l: 'Taxa de emulsão de projeto (L/m²)', t: 'n' }],
    lin: [...E, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'b0', l: 'Brita B0 (kg)', t: 'n' }, { k: 'b1', l: 'Brita B1 (kg)', t: 'n' }, { k: 'e1', l: 'Emulsão 1º banho (L)', t: 'n' }, { k: 'e2', l: 'Emulsão 2º banho (L)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), b = soma(ls, (l) => n(l.b0) + n(l.b1)), e = soma(ls, (l) => n(l.e1) + n(l.e2))
      const tb = a ? b / a : 0, te = a ? e / a : 0; const fora = (x, p) => n(p) && x && Math.abs(x - n(p)) / n(p) > 0.1
      return { mat: [['Brita', b, 'kg'], ['Emulsão', e, 'L']], res: [['Área executada', a, 'm²'], ['Brita aplicada', b, 'kg'], ['Taxa de brita no campo', tb, 'kg/m²'], ...(n(c.taxa_brita) ? [['Brita: diferença para o projeto', tb - n(c.taxa_brita), 'kg/m²']] : []), ['Emulsão aplicada', e, 'L'], ['Taxa de emulsão no campo', te, 'L/m²'], ...(n(c.taxa_emulsao) ? [['Emulsão: diferença para o projeto', te - n(c.taxa_emulsao), 'L/m²']] : [])], qtd: a, un: 'm²',
        alerta: fora(tb, c.taxa_brita) || fora(te, c.taxa_emulsao) ? 'Taxa de campo mais de 10% diferente da taxa de projeto.' : null } } },
  bgs: { nome: 'BGS: base e sub-base de brita graduada', linhasPapel: 15, cab: [{ k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }, { k: 'h_trab', l: 'Horas trabalhadas do caminhão (pagamento por hora)', t: 'n' }],
    lin: [...E, { k: 'lado', l: 'Lado' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (m)', t: 'n' }, { k: 'viagens', l: 'Viagens', t: 'n' }, { k: 'horarios', l: 'Horários das viagens (07:10, 07:55…)' }],
    lc: [['Volume aplicado (m³)', (l) => ext(l) * n(l.largura) * n(l.espessura)], ['Viagens contadas', (l) => vg(l)]],
    calc: (c, ls) => { const va = soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura)), vt = soma(ls, (l) => vg(l)) * n(c.capacidade)
      return { res: [['Volume aplicado (ext. × larg. × esp.)', va, 'm³'], ['Volume transportado (viagens × capacidade)', vt, 'm³'], ['Diferença', vt - va, 'm³']], qtd: va, un: 'm³' } } },
  reciclagem: { nome: 'Reciclagem de base', linhasPapel: 15, cab: [{ k: 'taxa_cimento', l: 'Taxa de cimento de projeto (kg/m²)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (%)', t: 'n', def: 10 }],
    lin: [...E, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (m)', t: 'n' }, { k: 'cimento', l: 'Cimento (kg)', t: 'n' }, { k: 'brita', l: 'Brita (t)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), v = soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura)), ci = soma(ls, (l) => n(l.cimento))
      return { mat: [['Cimento', ci, 'kg'], ['Brita', soma(ls, (l) => n(l.brita)), 't']], res: [['Área reciclada', a, 'm²'], ['Volume', v, 'm³'], ['Cimento', ci, 'kg'], ['Consumo de cimento', a ? ci / a : 0, 'kg/m²'], ...(n(c.taxa_cimento) ? [['Cimento: diferença para o projeto', (a ? ci / a : 0) - n(c.taxa_cimento), 'kg/m²'], ['Cimento planejado para a área', a * n(c.taxa_cimento), 'kg']] : []), ['Cimento por volume', v ? ci / v : 0, 'kg/m³'], ['Cimento em sacos de 50 kg', ci / 50, 'sc'], ['Brita', soma(ls, (l) => n(l.brita)), 't'], ['Brita por área', a ? soma(ls, (l) => n(l.brita)) * 1000 / a : 0, 'kg/m²']], qtd: a, un: 'm²',
        alerta: n(c.taxa_cimento) && a && Math.abs(ci / a - n(c.taxa_cimento)) / n(c.taxa_cimento) > (n(c.tolerancia) || 10) / 100 ? `Consumo de cimento de ${num(ci / a)} kg/m² fora do projeto (${num(c.taxa_cimento)} kg/m² ± ${num(n(c.tolerancia) || 10)}%).` : null } } },
  micro: { nome: 'Microrrevestimento', linhasPapel: 15, cab: [{ k: 'taxa_agregado', l: 'Taxa de agregado de projeto (kg/m²)', t: 'n' }, { k: 'taxa_emulsao', l: 'Taxa de emulsão de projeto (L/m²)', t: 'n' }, { k: 'esp_projeto', l: 'Espessura de projeto (mm)', t: 'n' }, { k: 'densidade', l: 'Densidade da mistura (t/m³)', t: 'n', def: 2.2 }],
    lin: [...E, { k: 'lado', l: 'Lado / faixa' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'agregado', l: 'Agregado (kg)', t: 'n' }, { k: 'emulsao', l: 'Emulsão (L)', t: 'n' }, { k: 'filer', l: 'Fíler / cimento (kg)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Agregado (kg/m²)', (l) => (ext(l) * n(l.largura) ? n(l.agregado) / (ext(l) * n(l.largura)) : 0)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), ag = soma(ls, (l) => n(l.agregado)), em = soma(ls, (l) => n(l.emulsao)), fi = soma(ls, (l) => n(l.filer))
      const ta = a ? ag / a : 0, te = a ? em / a : 0; const esp = a && n(c.densidade) ? (ag + fi) / 1000 / n(c.densidade) / a * 1000 : 0; const fora = (x, p) => n(p) && x && Math.abs(x - n(p)) / n(p) > 0.1
      return { mat: [['Agregado', ag, 'kg'], ['Emulsão', em, 'L'], ['Fíler', fi, 'kg']], res: [['Área executada', a, 'm²'], ['Agregado', ag, 'kg'], ['Taxa de agregado no campo', ta, 'kg/m²'], ...(n(c.taxa_agregado) ? [['Agregado: diferença para o projeto', ta - n(c.taxa_agregado), 'kg/m²']] : []),
        ['Emulsão', em, 'L'], ['Taxa de emulsão no campo', te, 'L/m²'], ...(n(c.taxa_emulsao) ? [['Emulsão: diferença para o projeto', te - n(c.taxa_emulsao), 'L/m²']] : []), ['Espessura estimada', esp, 'mm']], qtd: a, un: 'm²',
        alerta: fora(ta, c.taxa_agregado) || fora(te, c.taxa_emulsao) ? 'Taxa de campo mais de 10% diferente da taxa de projeto.' : n(c.esp_projeto) && esp && Math.abs(esp - n(c.esp_projeto)) / n(c.esp_projeto) > 0.15 ? `Espessura estimada de ${num(esp)} mm mais de 15% diferente do projeto (${num(c.esp_projeto)} mm).` : null } } },
  imprimacao: { nome: 'Imprimação e pintura de ligação', linhasPapel: 15, cab: [{ k: 'material', l: 'Ligante (CM-30, emulsão…)' }, { k: 'taxa_projeto', l: 'Taxa de projeto (L/m²)', t: 'n' }],
    lin: [...E, { k: 'lado', l: 'Lado' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'litros', l: 'Ligante aplicado (L)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)], ['Taxa (L/m²)', (l) => (ext(l) * n(l.largura) ? n(l.litros) / (ext(l) * n(l.largura)) : 0)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), lt = soma(ls, (l) => n(l.litros)); const tx = a ? lt / a : 0
      return { mat: [[c.material || 'Ligante', lt, 'L']], res: [['Área executada', a, 'm²'], ['Ligante aplicado', lt, 'L'], ['Taxa de campo', tx, 'L/m²'], ...(n(c.taxa_projeto) ? [['Diferença para o projeto', tx - n(c.taxa_projeto), 'L/m²']] : [])], qtd: a, un: 'm²',
        alerta: n(c.taxa_projeto) && tx && Math.abs(tx - n(c.taxa_projeto)) / n(c.taxa_projeto) > 0.1 ? `Taxa de ${num(tx)} L/m² mais de 10% diferente do projeto (${num(c.taxa_projeto)}).` : null } } },
  reparo: { nome: 'Reparo profundo e remendos', linhasPapel: 15, cab: [{ k: 'area_revisao', l: 'Área da revisão de projeto (m²)', t: 'n', d: 'Quantidade aprovada ou em análise na revisão de projeto.' }, { k: 'preco', l: 'Preço unitário do item (R$/m²)', t: 'n', d: 'Para calcular o reflexo financeiro da diferença.' }],
    lin: [{ k: 'segmento', l: 'Segmento / estaca' }, { k: 'solucao', l: 'Solução' }, { k: 'comprimento', l: 'Comprimento (m)', t: 'n' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (cm)', t: 'n' }, { k: 'area_projeto', l: 'Área de projeto (m²)', t: 'n' }],
    lc: [['Área (m²)', (l) => n(l.comprimento) * n(l.largura)], ['Volume (m³)', (l) => n(l.comprimento) * n(l.largura) * n(l.espessura) / 100]],
    calc: (c, ls) => { const a = soma(ls, (l) => n(l.comprimento) * n(l.largura)), pj = soma(ls, (l) => n(l.area_projeto))
      return { res: [['Reparos', ls.length, ''], ['Área executada', a, 'm²'], ['Volume', soma(ls, (l) => n(l.comprimento) * n(l.largura) * n(l.espessura) / 100), 'm³'], ...(pj ? [['Área de projeto', pj, 'm²'], ['Executado − projeto', a - pj, 'm²']] : []), ...(n(c.area_revisao) ? [['Área da revisão de projeto', n(c.area_revisao), 'm²'], ['Executado − revisão', a - n(c.area_revisao), 'm²']] : []),
        ...(n(c.preco) && pj ? [['Reflexo financeiro (executado − projeto)', (a - pj) * n(c.preco), 'R$']] : []), ...(n(c.preco) && n(c.area_revisao) ? [['Reflexo financeiro da revisão (revisão − projeto)', (n(c.area_revisao) - pj) * n(c.preco), 'R$'], ['Executado sem cobertura da revisão', Math.max(a - n(c.area_revisao), 0) * n(c.preco), 'R$']] : [])], qtd: a, un: 'm²',
        alerta: pj && a > pj * 1.05 ? `Área executada ${num(a)} m² acima da de projeto (${num(pj)} m²): confirme se há revisão com reflexo financeiro.` : null } } },
  cubacao: { nome: 'Cubação por estaca (áreas de seção)', linhasPapel: 25, cab: [{ k: 'local', l: 'Local / trecho' }, { k: 'fonte', l: 'Fonte e versão do levantamento' }, { k: 'empolamento', l: 'Empolamento (%)', t: 'n', d: 'Opcional: volume solto = volume no corte × (1 + empolamento).' }],
    lin: [{ k: 'estaca', l: 'Estaca', t: 'n' }, { k: 'corte', l: 'Área de corte (m²)', t: 'n' }, { k: 'aterro', l: 'Área de aterro (m²)', t: 'n' }],
    lc: [['Distância (m)', (l, i, ls) => (i ? Math.abs(n(l.estaca) - n(ls[i - 1].estaca)) * EST_M : 0)], ['Volume de corte (m³)', (l, i, ls) => (i ? (n(l.corte) + n(ls[i - 1].corte)) / 2 * Math.abs(n(l.estaca) - n(ls[i - 1].estaca)) * EST_M : 0)], ['Volume de aterro (m³)', (l, i, ls) => (i ? (n(l.aterro) + n(ls[i - 1].aterro)) / 2 * Math.abs(n(l.estaca) - n(ls[i - 1].estaca)) * EST_M : 0)]],
    calc: (c, ls) => { const v = (k) => ls.slice(1).reduce((a, l, i) => a + (n(l[k]) + n(ls[i][k])) / 2 * Math.abs(n(l.estaca) - n(ls[i].estaca)) * EST_M, 0); const vc = v('corte'), va = v('aterro')
      return { res: [['Seções', ls.length, ''], ['Extensão', ls.length > 1 ? Math.abs(n(ls[ls.length - 1].estaca) - n(ls[0].estaca)) * EST_M : 0, 'm'], ['Volume de corte', vc, 'm³'], ['Volume de aterro', va, 'm³'], ['Corte − aterro', vc - va, 'm³'], ...(n(c.empolamento) ? [['Volume de corte solto', vc * (1 + n(c.empolamento) / 100), 'm³']] : [])], qtd: vc || va, un: 'm³' } } },
  fresa: { nome: 'Fresagem', linhasPapel: 15, cab: [],
    lin: [...E, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (cm)', t: 'n' }, { k: 'viagens', l: 'Viagens', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)); return { res: [['Área fresada', a, 'm²'], ['Volume fresado', soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura) / 100), 'm³'], ['Viagens', soma(ls, (l) => n(l.viagens)), '']], qtd: a, un: 'm²' } } },
  dreno: { nome: 'Drenagem', linhasPapel: 15, cab: [],
    lin: [{ k: 'dispositivo', l: 'Dispositivo (bueiro, sarjeta, dreno)' }, { k: 'diametro', l: 'Diâmetro' }, ...E, { k: 'metros', l: 'Metros', t: 'n', d: 'Em branco: pelas estacas.' }, { k: 'bocas', l: 'Bocas', t: 'n' }],
    lc: [['Metros executados', (l) => n(l.metros) || ext(l)]],
    calc: (c, ls) => { const g = {}; for (const l of ls) g[l.dispositivo || '—'] = (g[l.dispositivo || '—'] || 0) + (n(l.metros) || ext(l)); const t = soma(Object.values(g), (x) => x)
      return { res: [...Object.entries(g).map(([k, v]) => [k, v, 'm']), ['Total', t, 'm'], ['Bocas', soma(ls, (l) => n(l.bocas)), 'un']], qtd: t, un: 'm' } } },
  conserva: { nome: 'Limpeza e conserva', linhasPapel: 15, cab: [],
    lin: [{ k: 'servico', l: 'Serviço (roçada, limpeza, tapa-buraco)' }, { k: 'km_ini', l: 'Km inicial', t: 'n' }, { k: 'km_fim', l: 'Km final', t: 'n' }, { k: 'quantidade', l: 'Quantidade', t: 'n' }, { k: 'unidade', l: 'Unidade' }],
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
}

// folha em branco para o apontador, já com obra, serviço, data e frente preenchidos
function imprimirEmBranco(tipo, f, obra) {
  const T = TIPOS[tipo]; const esc = (s) => String(s ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]))
  const cab = [['Obra', `${obra.codigo} · ${obra.nome}`], ['Data', dataBR(f.data)], ['Serviço', f.servico], ['Frente / equipe', f.frente || ''], ...T.cab.map((c) => [c.l, f.cabecalho?.[c.k] ?? ''])]
  const html = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>${esc(T.nome)}</title><style>
    body{font:12px Arial,sans-serif;margin:18px;color:#000} h1{font-size:16px;margin:0 0 2px} .sub{margin:0 0 10px}
    .cab{display:grid;grid-template-columns:repeat(3,1fr);gap:4px 14px;margin-bottom:10px} .cab div{border-bottom:1px solid #000;padding:3px 0;min-height:18px} .cab b{font-weight:600}
    table{width:100%;border-collapse:collapse} th,td{border:1px solid #000;padding:4px;height:22px} th{background:#eee;font-size:11px} td.n{width:26px;text-align:center}
    .ass{display:grid;grid-template-columns:repeat(3,1fr);gap:30px;margin-top:38px;text-align:center} .ass div{border-top:1px solid #000;padding-top:4px} @media print{button{display:none}}
  </style></head><body><h1>EAR · DAS Engenharia · ${esc(T.nome)}</h1><p class="sub">Ficha do apontador. Entregar ao controller no fim do expediente.</p>
  <div class="cab">${cab.map(([l, v]) => `<div><b>${esc(l)}:</b> ${esc(v)}</div>`).join('')}</div>
  <table><thead><tr><th>Nº</th>${T.lin.map((c) => `<th>${esc(c.l)}</th>`).join('')}${(T.assin || ['Visto']).map((a) => `<th>${esc(a)}</th>`).join('')}</tr></thead><tbody>
  ${Array.from({ length: T.linhasPapel }, (_, i) => `<tr><td class="n">${i + 1}</td>${T.lin.map(() => '<td></td>').join('')}${(T.assin || ['Visto']).map(() => '<td></td>').join('')}</tr>`).join('')}</tbody></table>
  <p>Observações (chuva, parada, retrabalho, motivo de baixa produção): ____________________________________________________________</p>
  <div class="ass"><div>Apontador</div><div>Encarregado</div><div>Controller (conferência)</div></div><script>window.onload=()=>window.print()</script></body></html>`
  const w = window.open('', '_blank'); if (!w) return avisar('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.')
  w.document.write(html); w.document.close()
}

function Editor({ id, itens, insumos, depositos, veiculos, onClose }) {
  const { obra } = useApp()
  const [f, setF] = useState(null); const [ls, setLs] = useState([]); const [ids, setIds] = useState([]); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false); const [sujo, setSujo] = useState(false)
  const carregar = async () => { const [fi, li] = await Promise.all([q(sb.from('fichas').select('*').eq('id', id).single()), q(sb.from('ficha_linhas').select('*').eq('ficha_id', id).order('ordem'))])
    setF(fi); setLs(li.length ? li.map((l) => ({ ...l.dados })) : [{}]); setIds(li.map((l) => l.id)); setSujo(false) }
  useEffect(() => { carregar().catch((e) => setErr(e.message)) /* eslint-disable-next-line */ }, [id])
  if (!f) return <Modal titulo="Ficha" onClose={() => onClose(false)}>{err ? <Erro msg={err} /> : <Carregando />}</Modal>
  const T = TIPOS[f.tipo]; const edita = !f.conferida
  const validas = ls.filter((l) => Object.values(l).some((v) => v !== '' && v != null))
  const r = T.calc(f.cabecalho || {}, validas)
  // materiais consumidos: o controller diz qual insumo do cadastro é cada um e de qual depósito saiu
  const mats = (r.mat || []).filter(([, v]) => v > 0); const mSel = f.cabecalho?._mat || {}
  const setMat = (rot, k, v) => setCab('_mat', { ...mSel, [rot]: { ...mSel[rot], [k]: v } })
  const setL = (i, k, v) => { setLs(ls.map((l, j) => (j === i ? { ...l, [k]: v } : l))); setSujo(true) }
  const setCab = (k, v) => { setF({ ...f, cabecalho: { ...f.cabecalho, [k]: v } }); setSujo(true) }
  const salvar = async () => {
    await q(sb.from('fichas').update({ cabecalho: f.cabecalho, frente: f.frente || null, item_id: f.item_id || null, obs: f.obs || null }).eq('id', id))
    // grava as linhas novas antes de apagar as antigas, para nunca ficar sem nada se a conexão cair no meio
    const novas = validas.length ? await q(sb.from('ficha_linhas').insert(validas.map((d, i) => ({ ficha_id: id, ordem: i + 1, dados: d }))).select('id')) : []
    if (ids.length) await q(sb.from('ficha_linhas').delete().in('id', ids))
    setIds(novas.map((x) => x.id)); setSujo(false)
  }
  const acao = async (conferir) => { if (ocupado) return
    setErr(null); setOcupado(true)
    try { if (edita) await salvar()
      if (conferir) { const semProd = r.qtd == null
        if (!semProd && !(r.qtd > 0)) throw new Error('A quantidade calculada da ficha é zero. Confira as estacas e as dimensões das linhas antes de conferir.')
        // item do contrato medido em m³·km ou t·km: a ficha de viagens lança o momento de transporte
        const itFicha = itens.find((i) => i.id === f.item_id); const porMomento = f.tipo === 'viagens' && itFicha && ['m3km', 'tkm'].includes(unNorm(itFicha.unidade)) && r.momento > 0
        if (!semProd && itFicha && !porMomento && unNorm(itFicha.unidade) !== unNorm(r.un)) throw new Error(`A ficha lança em ${r.un} e o item ${itFicha.codigo} do contrato é medido em ${itFicha.unidade}. Escolha um item da mesma unidade ou deixe a ficha sem item.`)
        if (!(await confirmar(semProd ? (f.tipo === 'diario_eh' ? 'As horas trabalhadas e paradas de cada equipamento serão lançadas no apontamento de equipamentos desta data.' : f.tipo === 'topografia' ? 'Cada linha com “Serviço liberado” preenchido vira uma liberação de frente para o serviço e a frente desta ficha, na data da ficha.' : 'Esta ficha é só de controle: será marcada como conferida, sem lançamento na produção.') : `Serão lançados ${porMomento ? num(r.momento, 2) + ' ' + itFicha.unidade + ' (momento de transporte)' : num(r.qtd, 4) + ' ' + r.un} na produção de ${dataBR(f.data)}, serviço ${f.servico}.`, { titulo: 'Conferir ficha', ok: semProd ? 'Marcar como conferida' : 'Conferir e lançar na produção' }))) return
        const extra = {}
        const mm = mats.map(([rot, v]) => ({ insumo_id: mSel[rot]?.insumo_id || null, deposito_id: mSel[rot]?.deposito_id || null, quantidade: Math.round((mSel[rot]?.qtd === '' || mSel[rot]?.qtd == null ? v : n(mSel[rot].qtd)) * 10000) / 10000 })).filter((x) => x.insumo_id && x.quantidade > 0)
        if (mm.length) extra.materiais = mm
        if (r.momento) extra.momento = Math.round(r.momento * 100) / 100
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
  const excluir = async () => { const m = await pedirMotivo('Esta ficha será excluída.', 'Excluir ficha'); m && tentar(() => excluirMotivo('fichas', id, m), () => onClose(true)) }
  const tipoInput = (c) => (c.t === 'n' ? 'number' : c.t === 'h' ? 'time' : 'text')
  // a foto do papel fica guardada com a ficha; pode ser anexada mesmo depois de conferida
  const anexar = (arq) => arq && tentar(async () => { if (arq.size > 15 * 1024 * 1024) throw new Error('O arquivo passa de 15 MB.')
    const caminho = `${obra.id}/fichas/${id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`; const { error } = await sb.storage.from('anexos').upload(caminho, arq); if (error) throw new Error(error.message)
    await q(sb.rpc('ficha_anexar', { p_id: id, p_path: caminho })); setF((x) => ({ ...x, anexo_path: caminho })) }, null, 'Ficha em papel anexada.')
  const verAnexo = () => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(f.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })

  return (
    <Modal titulo={`${T.nome} · ${dataBR(f.data)}`} onClose={() => onClose(true)} largo>
      <div className="linha"><Selo tom={f.conferida ? 'ok' : 'alerta'}>{f.conferida ? `Conferida por ${f.conferida_por}` : 'Em digitação'}</Selo><span>{f.servico}</span>{f.producao_id && <Selo tom="azul">lançada na produção</Selo>}
        <button className="sec" onClick={() => imprimirEmBranco(f.tipo, f, obra)}>Imprimir ficha em branco</button></div>
      <div className="form">
        <label><span>Frente / equipe</span><input disabled={!edita} value={f.frente || ''} onChange={(e) => { setF({ ...f, frente: e.target.value }); setSujo(true) }} /></label>
        <label><span>Item do contrato</span><select disabled={!edita} value={f.item_id || ''} onChange={(e) => { setF({ ...f, item_id: e.target.value }); setSujo(true) }}><option value="">—</option>{itens.map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></label>
        {f.tipo === 'viagens' && <label><span>Veículo cadastrado (carreteiro)</span><select disabled={!edita} value={f.cabecalho?.veiculo_id || ''} aria-label="Veículo cadastrado"
          onChange={(e) => { const v = veiculos.find((x) => x.id === e.target.value); setF({ ...f, cabecalho: { ...f.cabecalho, veiculo_id: v?.id || '', ...(v ? { placa: v.placa + (v.prefixo ? ' / ' + v.prefixo : ''), contratada: v.fornecedores?.razao || '', capacidade: v.cubagem_m3 ?? f.cabecalho?.capacidade ?? '' } : {}) } }); setSujo(true) }}>
          <option value="">(digitar placa, contratada e capacidade)</option>{veiculos.map((v) => <option key={v.id} value={v.id}>{v.placa}{v.prefixo ? ' / ' + v.prefixo : ''} · {v.fornecedores?.razao} · {v.cubagem_m3 || '?'} m³</option>)}</select>
          <small>Escolhendo o veículo, a placa, a contratada e o volume vêm do cadastro (Cadastros → Fornecedores → Veículos de terceiros).</small></label>}
        {T.cab.map((c) => <label key={c.k}><span>{c.l}</span><input type={tipoInput(c)} step="any" disabled={!edita} value={f.cabecalho?.[c.k] ?? ''} onChange={(e) => setCab(c.k, e.target.value)} />{c.d && <small>{c.d}</small>}</label>)}
      </div>
      <div className="rolagem"><table className="ficha">
        <thead><tr><th>Nº</th>{T.lin.map((c) => <th key={c.k}>{c.l}</th>)}{(T.lc || []).map(([l]) => <th key={l} className="dir">{l}</th>)}<th /></tr></thead>
        <tbody>{ls.map((l, i) => <tr key={i}><td>{i + 1}</td>
          {T.lin.map((c, j) => <td key={c.k}>{c.op
            ? <select disabled={!edita} value={l[c.k] ?? ''} onChange={(e) => setL(i, c.k, e.target.value)} aria-label={`${c.l} linha ${i + 1}`}><option value="">—</option>{c.op.map((o) => <option key={o}>{o}</option>)}</select>
            : <input type={tipoInput(c)} step="any" disabled={!edita} value={l[c.k] ?? ''} onChange={(e) => setL(i, c.k, e.target.value)} aria-label={`${c.l} linha ${i + 1}`} style={{ textAlign: c.t === 'n' ? 'right' : 'left' }}
              onKeyDown={(e) => { if (e.key === 'Enter' && i === ls.length - 1 && j === T.lin.length - 1) { e.preventDefault(); setLs([...ls, {}]) } }} />}</td>)}
          {(T.lc || []).map(([lb, fn]) => <td key={lb} className="dir">{num(fn(l, i, ls, f.cabecalho || {}), 3)}</td>)}
          <td>{edita && ls.length > 1 && <button className="link perigo" aria-label={'Remover linha ' + (i + 1)} onClick={() => { setLs(ls.filter((_, j) => j !== i)); setSujo(true) }}>✕</button>}</td></tr>)}</tbody>
      </table></div>
      <div className="form"><label className="cheio"><span>Observações do apontador (chuva, parada, retrabalho, motivo de baixa produção)</span><textarea disabled={!edita} value={f.obs || ''} onChange={(e) => { setF({ ...f, obs: e.target.value }); setSujo(true) }} /></label>
        <label><span>Foto ou PDF da ficha em papel {f.anexo_path ? '· já anexada' : ''}</span><input type="file" accept=".pdf,image/*" onChange={(e) => anexar(e.target.files[0])} aria-label="Foto da ficha" /></label>
        {f.anexo_path && <label><span>&nbsp;</span><button type="button" className="sec" onClick={verAnexo}>Abrir a ficha anexada</button></label>}</div>
      {edita && <div><button className="sec" onClick={() => setLs([...ls, {}])}>+ Linha</button> <small className="nota">Enter no último campo abre a próxima linha.</small></div>}
      <div className="cartoes">{r.res.map(([l, v, u]) => <div className="kpi" key={l}><span>{l}</span><b>{num(v, 3)}</b><small>{u}</small></div>)}</div>
      {r.alerta && <p className="erro">{r.alerta}</p>}
      {mats.length > 0 && r.qtd != null && <section className="bloco"><div className="bloco-topo"><h3>Materiais consumidos</h3></div>
        <p className="nota">Escolha o insumo do cadastro para cada material. Com o depósito informado, a quantidade baixa do estoque ao conferir; o consumo entra no comparativo plano × campo. A quantidade deve estar na unidade de consumo do insumo. Sem insumo, o material fica só na ficha.</p>
        <table><thead><tr><th>Material da ficha</th><th className="dir">Na ficha</th><th>Insumo</th><th className="dir">Quantidade a baixar</th><th>Depósito</th></tr></thead>
          <tbody>{mats.map(([rot, v, u]) => { const ins = insumos.find((i) => i.id === mSel[rot]?.insumo_id); return <tr key={rot}><td>{rot}</td><td className="dir">{num(v, 3)} {u}</td>
            <td><select disabled={!edita} value={mSel[rot]?.insumo_id || ''} onChange={(e) => setMat(rot, 'insumo_id', e.target.value)} aria-label={`Insumo de ${rot}`}><option value="">(não lançar)</option>{insumos.map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></td>
            <td className="dir"><input type="number" step="any" disabled={!edita} style={{ width: 110, textAlign: 'right' }} value={mSel[rot]?.qtd ?? ''} placeholder={String(Math.round(v * 1000) / 1000)} onChange={(e) => setMat(rot, 'qtd', e.target.value)} aria-label={`Quantidade de ${rot}`} /> {ins ? ins.unidade_consumo || ins.unidade : ''}</td>
            <td><select disabled={!edita} value={mSel[rot]?.deposito_id || ''} onChange={(e) => setMat(rot, 'deposito_id', e.target.value)} aria-label={`Depósito de ${rot}`}><option value="">(sem baixa de estoque)</option>{depositos.map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select></td></tr> })}</tbody></table></section>}
      <Erro msg={err} />
      <div className="form-acoes">
        {edita ? <><button className="link perigo" onClick={excluir}>Excluir ficha</button><button className="sec" disabled={ocupado} onClick={() => acao(false)}>{sujo ? 'Salvar' : 'Salvo'}</button>
          <button disabled={ocupado || !validas.length} onClick={() => acao(true)}>{r.qtd == null ? 'Marcar como conferida' : 'Conferir e lançar na produção'}</button></>
          : <button className="sec" onClick={reabrir}>Reabrir conferência</button>}</div>
    </Modal>
  )
}

export default function Fichas() {
  const { obra, servicos } = useApp()
  defEstaca(obra.estaca_m)
  const [ed, setEd] = useState(null); const [filtro, setFiltro] = useState(''); const [aba, setAba] = useState('fichas'); const [mes, setMes] = useState(hojeISO().slice(0, 7))
  const { dados: car } = useDados(async () => (aba === 'car' ? q(sb.rpc('carreteiros_resumo', { p_obra: obra.id, p_ini: mes + '-01', p_fim: fimDoMes(mes + '-01') })) : null), [obra.id, aba, mes])
  const { dados: rel } = useDados(async () => (aba === 'car' ? q(sb.rpc('viagens_relatorio', { p_obra: obra.id, p_ini: mes + '-01', p_fim: fimDoMes(mes + '-01') })) : null), [obra.id, aba, mes])
  const { dados, erro, recarregar } = useDados(async () => {
    const [fichas, itens, insumos, depositos, veiculos] = await Promise.all([q(sb.from('fichas').select('*, ficha_linhas(dados, ordem)').eq('obra_id', obra.id).order('data', { ascending: false }).limit(400)), q(sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo')),
      q(sb.from('insumos').select('id, codigo, descricao, unidade, unidade_consumo').order('codigo')), q(sb.from('depositos').select('id, nome').eq('obra_id', obra.id).order('nome')),
      q(sb.from('veiculos_terceiros').select('id, placa, prefixo, cubagem_m3, fornecedores(razao)').eq('ativo', true).order('placa')).catch(() => [])])
    return { fichas, itens, insumos, depositos, veiculos }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const nova = async (soImprimir) => { const r = await perguntar(soImprimir ? 'Imprimir ficha em branco' : 'Nova ficha', [{ k: 'tipo', label: 'Ficha', req: true, options: Object.entries(TIPOS).map(([v, t]) => ({ v, l: t.nome })) }, { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() },
      { k: 'servico', label: 'Serviço', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) }, { k: 'frente', label: 'Frente / equipe' }], { msg: soImprimir ? 'A folha sai com obra, serviço, data e frente já preenchidos, na mesma ordem de colunas da tela de digitação.' : 'Digite na mesma ordem do papel. Ao conferir, a quantidade do dia vai para a produção.', ok: soImprimir ? 'Imprimir' : 'Abrir ficha' })
    if (!r) return
    if (soImprimir) return imprimirEmBranco(r.tipo, { data: r.data, servico: r.servico, frente: r.frente, cabecalho: {} }, obra)
    const cab = Object.fromEntries(TIPOS[r.tipo].cab.filter((c) => c.def != null).map((c) => [c.k, c.def]))
    // parâmetros técnicos do planejamento aprovado do ano viram o padrão da ficha
    const pp = (await sb.from('planejamentos').select('parametros').eq('obra_id', obra.id).eq('ano', Number(r.data.slice(0, 4))).eq('status', 'aprovado').order('versao', { ascending: false }).limit(1)).data?.[0]?.parametros || {}
    const MAPA = { aplicacao: { densidade: 'densidade_cbuq', esp_projeto: 'esp_cbuq_cm', tolerancia: 'tol_esp_cm' }, usina: { teor_projeto: 'teor_cap_pct' }, imprimacao: { taxa_projeto: 'taxa_imprimacao' },
      tsd: { taxa_brita: 'taxa_brita_tsd', taxa_emulsao: 'taxa_emulsao_tsd' }, micro: { densidade: 'densidade_micro', esp_projeto: 'esp_micro_mm' } }[r.tipo] || {}
    for (const [campo, chave] of Object.entries(MAPA)) if (pp[chave] != null && pp[chave] !== '') cab[campo] = pp[chave]
    // densidade do CBUQ com vigência (Cadastros → Parâmetros com vigência) tem prioridade sobre a do plano
    if (r.tipo === 'aplicacao') { const d = (await sb.rpc('parametro_vigente', { p_obra: obra.id, p_chave: 'densidade_cbuq', p_data: r.data })).data; if (d != null) cab.densidade = Number(d) }
    tentar(async () => setEd((await q(sb.from('fichas').insert({ obra_id: obra.id, tipo: r.tipo, data: r.data, servico: r.servico, frente: r.frente || null, cabecalho: cab }).select().single())).id), recarregar) }
  const lista = dados.fichas.filter((f) => !filtro || f.tipo === filtro)
  return (<>
    <div className="abas">{[['fichas', 'Fichas'], ['car', 'Resumo de carreteiros']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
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
        <button className="sec" onClick={() => nova(true)}>Imprimir ficha em branco</button><button onClick={() => nova(false)}>+ Nova ficha</button></div>
      <p className="nota">O apontador preenche em papel no campo e entrega no fim do dia; o controller digita aqui no mesmo dia. Cada ficha calcula o seu resumo (volume, momento de transporte, toneladas, espessura, taxa) e, ao ser conferida, lança a quantidade na produção diária.</p>
      <div className="rolagem"><table>
        <thead><tr><th>Data</th><th>Ficha</th><th>Serviço</th><th>Frente</th><th className="dir">Linhas</th><th>Resumo</th><th>Situação</th><th>Digitada por</th><th /></tr></thead>
        <tbody>{lista.map((f) => { const T = TIPOS[f.tipo]; const r = T ? T.calc(f.cabecalho || {}, [...f.ficha_linhas].sort((a, b) => a.ordem - b.ordem).map((l) => l.dados)) : { res: [] }
          return <tr key={f.id} className="clicavel" onClick={() => setEd(f.id)}><td>{dataBR(f.data)}</td><td>{T?.nome || f.tipo}</td><td>{f.servico}</td><td>{f.frente || '—'}</td><td className="dir">{f.ficha_linhas.length}</td>
            <td>{r.res.slice(-2).map(([l, v, u]) => `${l}: ${num(v, 2)} ${u}`).join(' · ')}{r.alerta && <> <Selo tom="ruim">fora da tolerância</Selo></>}</td>
            <td><Selo tom={f.conferida ? 'ok' : 'alerta'}>{f.conferida ? 'Conferida' : 'Em digitação'}</Selo></td><td>{f.criado_por}</td><td className="acoes">Abrir</td></tr> })}
          {!lista.length && <tr><td colSpan="9" className="vazio">Nenhuma ficha digitada.</td></tr>}</tbody>
      </table></div>
      {ed && <Editor id={ed} itens={dados.itens} insumos={dados.insumos} depositos={dados.depositos} veiculos={dados.veiculos} onClose={() => { setEd(null); recarregar() }} />}
    </section>}
  </>)
}
