# Geradores dos documentos do cliente

Geram os PDFs e o Word de `docs/` a partir dos arquivos `.md`, com a identidade da Drap (capa, cabeçalho e rodapé, miolo e fecho). O texto fica sempre no `.md`; o PDF e o Word são só a apresentação.

| Chave | Texto (edite este) | Sai em |
|---|---|---|
| `relatorio` | `docs/relatorio-plataforma-e-participacao.md` | `.pdf` |
| `definicoes` | `docs/definicoes-pendentes-cliente.md` | `.pdf` e `.docx` |
| `guia` | `docs/guia-primeiro-uso.md` | `.pdf` |
| `roteiro-cliente` | `docs/roteiro-demonstracao-cliente.md` | `.pdf` |
| `roteiro` | `docs/roteiro-demonstracao.md` (uso interno, do apresentador) | `.pdf` |

## Preparar (uma vez)

Precisa do Node 20 ou mais novo. Nesta pasta:

```bash
npm install
```

```bash
npx playwright install chromium
```

As dependências ficam só aqui (`scripts/documentos/node_modules`); o sistema publicado não as usa.

O `package-lock.json` fixa as versões, inclusive a do navegador que o Playwright baixa. Isso importa: outra versão do navegador quebra as linhas em pontos diferentes, e as páginas deixam de sair iguais às que estão em `docs/`. No Linux sem interface gráfica, se o navegador reclamar de bibliotecas do sistema, use `npx playwright install --with-deps chromium`.

## Gerar

Todos os documentos:

```bash
npm run gerar
```

Só alguns:

```bash
node gerar.cjs guia definicoes
```

Os arquivos são gravados direto em `docs/`, por cima dos anteriores. Confira o resultado antes de publicar.

## O que mudar e onde

- **Texto do documento:** no `.md` correspondente.
- **Título e texto da capa, cabeçalho, rodapé e data da capa:** na lista `DOCS`, no começo de `gerar.cjs`. No relatório, a data vem da linha `Posição em dd/mm/aaaa` do próprio `.md`.
- **Cores, fontes e medidas:** nos blocos `CSS`, `CSS_CAPA` e `CSS_MIOLO` de `gerar.cjs`. O Word tem as cores no começo de `definicoes-word.cjs`.
- **Logo:** o símbolo está desenhado em `SIMBOLO` (`gerar.cjs`); o Word usa `logo-drap.png`, que é o mesmo desenho.
- **Documento novo:** acrescente uma entrada em `DOCS` com o `.md`, o `.pdf` de saída e os textos da capa.

## Como o texto vira página

- A primeira linha do `.md` (título `#`) não vai para o miolo; o título da capa é o de `DOCS`.
- Títulos `## 1. Assunto` e `## Parte 1 · Assunto` ganham o número em destaque. Os demais ganham uma marca vermelha.
- No relatório, o quadro "Situação frente à especificação" vira cinco cartões, e a seção 5 abre a última página. Se o quadro mudar de formato, o gerador para e avisa.
- Tabela de até 6 linhas não se divide entre duas páginas; as maiores continuam na página seguinte, repetindo o cabeçalho.
- No Word das definições, cada item numerado vira uma linha de tabela com espaço para a resposta, e cada marcador da seção final ganha uma linha "Resposta da DAS".

## Testado

Em 20/12/2026 a instalação foi feita do zero num clone novo do repositório (Linux, Node 22): `npm install`, `npx playwright install chromium` e `npm run gerar`, sem nenhuma dependência de fora desta pasta. Os arquivos de `docs/` são os que saíram desse teste.

## Limites conhecidos

- Não foi testado no Windows nem no macOS.
- O Word foi conferido convertendo pelo LibreOffice. Abra no Microsoft Word antes de enviar ao cliente.
