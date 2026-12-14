import { useState } from 'react'
import { Crud } from '../lib/Crud'
import { useApp } from '../App'
import Indices from './Indices'

export default function Cadastros() {
  const { eh, servicos, ccs, obras, recarregarApp } = useApp()
  const optCC = ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` }))
  const abas = [
    eh('diretor') && ['obras', 'Obras'],
    ['servicos', 'Serviços'], ['ccs', 'Centros de custo'], ['insumos', 'Insumos'], ['fornecedores', 'Fornecedores'],
    eh('diretor', 'engenheiro', 'dp') && ['funcoes', 'Funções'],
    eh('diretor', 'financeiro', 'engenheiro', 'controller') && ['indices', 'Índices de reajuste'],
  ].filter(Boolean)
  const [aba, setAba] = useState(abas[0][0])
  const dir = eh('diretor')

  return (
    <>
      <div className="abas">{abas.map(([id, n]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{n}</button>)}</div>
      {aba === 'obras' && <Crud table="obras" titulo="Obras" order="codigo" podeExcluir={false} aoMudar={recarregarApp} cols={[
        { k: 'codigo', label: 'Código', req: true }, { k: 'nome', label: 'Nome', req: true }, { k: 'rodovia', label: 'Rodovia', hide: true },
        { k: 'trecho', label: 'Trecho', hide: true }, { k: 'extensao_km', label: 'Extensão (km)', type: 'number', hide: true },
        { k: 'municipio', label: 'Município(s)', hide: true }, { k: 'cliente', label: 'Cliente' }, { k: 'contrato', label: 'Nº do contrato' },
        { k: 'data_inicio', label: 'Início', type: 'date' }, { k: 'prazo_dias', label: 'Prazo (dias)', type: 'number', hide: true },
        { k: 'tipo', label: 'Tipo', type: 'select', def: 'obra', req: true, options: [{ v: 'obra', l: 'Obra' }, { v: 'projeto', l: 'Projeto' }] },
        { k: 'regime', label: 'Regime tributário', hide: true }, { k: 'iss_pct', label: 'ISSQN (%)', type: 'number', def: 0, hide: true },
        { k: 'desagio_pct', label: 'Deságio (%)', type: 'number', def: 0 },
        { k: 'desvio_pct', label: 'Desvio que exige justificativa (%)', type: 'number', def: 5, hide: true },
        { k: 'desvio_valor', label: 'Desvio que exige justificativa (R$)', type: 'money', def: 1000, hide: true },
        { k: 'data_base', label: 'Data-base do contrato (reajuste)', type: 'date', hide: true, dica: 'Mês do índice inicial. Em branco, a obra não reajusta.' },
        { k: 'reajuste_inicio', label: 'Reajustar medições a partir de', type: 'date', hide: true, dica: 'Em branco = desde a data-base. Use quando o reajuste só vale após o aniversário do contrato.' },
        { k: 'prazo_recebimento_dias', label: 'Prazo de recebimento do cliente (dias após a NF)', type: 'number', def: 30, hide: true },
        { k: 'caixa_fundo', label: 'Fundo fixo do caixa da obra (R$)', type: 'money', def: 0, hide: true },
        { k: 'situacao', label: 'Situação', type: 'select', def: 'ativa', req: true, options: ['ativa', 'paralisada', 'encerrada'].map((v) => ({ v, l: v })) },
      ]} />}
      {aba === 'servicos' && <Crud table="servicos" pk="codigo" titulo="Serviços (composições de custo)" order="ordem" podeEditar={dir} podeExcluir={false} aoMudar={recarregarApp} cols={[
        { k: 'codigo', label: 'Código', req: true }, { k: 'nome', label: 'Serviço', req: true }, { k: 'ordem', label: 'Ordem', type: 'number', def: 99 },
        { k: 'ativo', label: 'Ativo', type: 'bool', def: true },
      ]} />}
      {aba === 'ccs' && <>
        <p className="nota">Numeração CC0001 a CC0048 na ordem do planejamento. O grupo (GCC) de cada linha é uma sugestão inicial e deve ser confirmado pelo diretor.</p>
        <Crud table="centros_custo" pk="codigo" titulo="Centros de custo" order="ordem" podeEditar={dir} podeExcluir={false} aoMudar={recarregarApp} cols={[
          { k: 'codigo', label: 'Código', req: true }, { k: 'ordem', label: 'Ordem', type: 'number', req: true }, { k: 'nome', label: 'Linha de custo', req: true },
          { k: 'tipo', label: 'Tipo', type: 'select', req: true, options: [{ v: 'indireto', l: 'Indireto' }, { v: 'direto', l: 'Direto' }] },
          { k: 'gcc', label: 'Grupo (GCC)', type: 'select', options: ['Pessoal', 'Serviços', 'Infraestrutura', 'Equipamentos', 'Materiais', 'Combustíveis'].map((v) => ({ v, l: v })) },
        ]} /></>}
      {aba === 'insumos' && <Crud table="insumos" titulo="Insumos" order="codigo" podeEditar={eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip')} cols={[
        { k: 'codigo', label: 'Código', req: true }, { k: 'descricao', label: 'Descrição', req: true }, { k: 'unidade', label: 'Unidade', req: true },
        { k: 'cc', label: 'CC padrão', type: 'select', options: optCC }, { k: 'estoque', label: 'Controla estoque físico', type: 'bool' },
        { k: 'unidade_consumo', label: 'Unidade de consumo', hide: true, dica: 'Se diferente da unidade de compra (ex.: compra em m³, consome em t).' }, { k: 'fator_conversao', label: 'Fator de conversão (compra → consumo)', type: 'number', def: 1, hide: true, dica: 'Ex.: densidade para converter m³ em tonelada.' },
      ]} />}
      {aba === 'fornecedores' && <Crud table="fornecedores" titulo="Fornecedores e terceiros" order="razao" podeEditar={!eh('dp')} cols={[
        { k: 'razao', label: 'Razão social', req: true }, { k: 'cnpj', label: 'CNPJ / CPF' },
        { k: 'tipo', label: 'Tipo', type: 'select', options: ['Fornecedor de material', 'Locador de equipamento', 'Transportador / carreteiro', 'Subempreiteiro', 'Prestador de serviço'].map((v) => ({ v, l: v })) },
        { k: 'prazo_dias', label: 'Prazo padrão (dias)', type: 'number' },
        { k: 'banco_codigo', label: 'Código do banco (3 dígitos)', hide: true, dica: 'Para o arquivo de pagamento ao banco. Ex.: 001, 237, 341.' }, { k: 'agencia', label: 'Agência (sem dígito)', hide: true }, { k: 'conta', label: 'Conta (sem dígito)', hide: true }, { k: 'conta_dv', label: 'Dígito da conta', hide: true },
        { k: 'pix_tipo', label: 'Tipo de chave PIX', type: 'select', hide: true, options: [{ v: 'cpf_cnpj', l: 'CPF / CNPJ (o do cadastro)' }, { v: 'telefone', l: 'Telefone' }, { v: 'email', l: 'E-mail' }, { v: 'aleatoria', l: 'Chave aleatória' }], dica: 'Com chave PIX, o arquivo de pagamento usa PIX em vez de TED.' },
        { k: 'pix_chave', label: 'Chave PIX', hide: true, dica: 'Deixe em branco quando a chave é o próprio CPF/CNPJ.' },
      ]} />}
      {aba === 'indices' && <Indices />}
      {aba === 'funcoes' && <Crud table="funcoes" titulo="Funções e salário de referência" order="nome" podeEditar={eh('diretor', 'dp')} cols={[
        { k: 'nome', label: 'Função', req: true }, { k: 'salario_ref', label: 'Salário base de referência', type: 'money' },
        { k: 'tipo', label: 'Tipo', type: 'select', def: 'direto', req: true, options: [{ v: 'direto', l: 'Direto' }, { v: 'indireto', l: 'Indireto' }] },
      ]} />}
    </>
  )
}
