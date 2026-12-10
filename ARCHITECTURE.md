# Arquitetura

O AI-RUST-IsiX-Plugin é um bundle Swift ARM64 carregado pelo IsiX pelo IsiXPluginKit API 1. O comando fica em **Plugins → Outros** e usa a série de TC do visualizador ativo. O executável ARM64 roda como subprocesso local. O motor usa o RDS 0.12.13 para leitura DICOM, inferência e escrita do DICOM SEG.

```mermaid
flowchart LR
    A[Série TC aberta no IsiX] --> B[Plugin Swift]
    B --> C[Manifesto com UIDs e caminhos]
    C --> D[Subprocesso Rust]
    E[Pesos locais] --> D
    D --> F[DICOM SEG binário e metadados]
    F --> G[Importação no estudo de origem]
```

- `Plugin/` contém o projeto Xcode, a entrada de menu, a janela, o controle da tarefa e o subprocesso. O SDK fornece os arquivos da série e a API de importação.
- `Engine/isix_engine.rs` adapta o RDS. A inferência verifica a presença do cache local de pesos e valida os cabeçalhos DICOM. O volume do RDS só segue para inferência se a posição, orientação, dimensões e espaçamento de cada corte corresponderem à grade.
- `Engine/rds-label-map.patch` acrescenta ao exportador do RDS a leitura direta do mapa u8, a indicação de algoritmo automático a referência ao SOP original por quadro e um Tracking UID por segmento. No caminho usado pelo plugin, o escritor usa comprimentos definidos nas sequências e nos itens para compatibilidade com o decodificador do IsiX. O build aplica o patch apenas em `build/rds-source/`.
- `Scripts/` contém os comandos de build, instalação, provisionamento e teste de ponta a ponta sem o IsiX.

## Contrato local 1

O plugin cria um diretório temporário privado. O manifesto JSON identifica Study e Series Instance UID e lista os pares de SOP Instance UID e caminho de cada corte. O motor recebe o manifesto, o diretório de pesos, o backend escolhido e o diretório de saída como argumentos separados.

A tarefa bem-sucedida grava `seg.dcm` e `result.json`. O resultado identifica o estudo e a série de origem, a série derivada, modelo, backend efetivo e tempos de leitura, inferência e exportação. O plugin confere o contrato e os UIDs antes de chamar a importação e apaga a pasta temporária ao terminar. O SEG e os metadados são persistidos antes da importação, em pasta privada agrupada por estudo ou na pasta de trabalho escolhida pelo usuário. O painel de log mostra apenas eventos e tempos técnicos. Durante a inferência, o motor publica marcos conhecidos e contadores de submodelo e bloco no diretório temporário da tarefa. O plugin consulta esse arquivo enquanto o subprocesso roda.

O comando `catalog` entrega ao Swift os modelos CT permitidos, agrupados em Anatomia geral, Abdome / pelve, Coluna, Tórax e Crânio. O adaptador resolve cada ID no catálogo fixado do RDS e informa o número de classes e os bytes que faltam baixar. O comando `provision` usa o carregador de cada família e inclui as dependências do modelo de recorte quando presentes. As instalações que compartilham cache são serializadas por um lock de arquivo. O download é explícito, leva apenas o ID do modelo e o diretório de pesos, e pode ser cancelado. A inferência continua local, com GPU Metal ou CPU por seleção explícita. A resolução indicada pertence à grade interna de inferência. O mapa resultante retorna à grade da TC de origem.

## Série de revisão opcional

O motor pode gerar um volume RGBA na mesma grade da TC, com janela fixa de partes moles e cores dos segmentos gravadas nos pixels. O motor valida posição, orientação e espaçamento contra os cabeçalhos DICOM de origem. O plugin confere o conjunto de SOP Instance UIDs do resultado, reconstrói a geometria a partir dessa grade e usa o SDK para gravar e importar uma série colorida derivada com sufixo `_TotalSegmentator`. Para o SEG, o exportador copia os campos de associação do cabeçalho original que o IsiX usa na indexação, incluindo nome, ID e data de nascimento, além do UID do estudo. Depois de abrir o painel, a tarefa usa os UIDs da série selecionada e os arquivos da base, independentemente da janela do visualizador. Os pixels de revisão são temporários até a gravação da série pelo IsiX. O plugin envia os pixels ao SDK em lotes, com um único UID de revisão e números de instância contínuos. Depois de gravar todos os cortes, importa a série no estudo e pede ao IsiX que a abra. O atalho Control + Shift + R associa a TC aberta à última revisão dessa série na sessão.

### Memória na inferência

No macOS, o RDS usa um teto fixo de 3 GiB para o acumulador de escores. A necessidade sem divisão em faixas é `4 × classes do submodelo × profundidade do bloco × linhas × colunas` em bytes, usando as dimensões da grade reamostrada. O teto é comum a ambos os modelos. A convolução GPU usa um limite separado de 256 MiB para a matriz auxiliar de cada pedaço de saída. Os pesos, ativações e outros buffers usam alocações próprias. O pico de footprint medido por `time -l` descreve o processo, e o conjunto de trabalho recomendado pelo Metal descreve a GPU.

### Perfis anatômicos

Swift sugere o perfil a partir dos nomes DICOM e envia a seleção no manifesto para as variantes TotalSegmentator Total v2 e v3. O adaptador Rust resolve as classes no catálogo e usa `AutoModel::parts_holding` nos modelos multipartes. O mesmo filtro de rótulos alimenta a exportação SEG e a revisão colorida. As demais tarefas usam o perfil Completo e preservam suas classes próprias.
