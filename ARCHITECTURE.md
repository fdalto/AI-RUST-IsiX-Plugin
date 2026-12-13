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
- `Engine/rds-label-map.patch` acrescenta ao exportador do RDS a leitura direta do mapa u8, a indicação de algoritmo automático a referência ao SOP original por quadro e um Tracking UID por segmento. No caminho usado pelo plugin, o escritor usa comprimentos definidos nas sequências e nos itens para compatibilidade com o decodificador do IsiX. O build aplica os patches apenas em `build/rds-source/`, na ordem de `Scripts/build-engine.sh`.
- `Engine/rds-slice-spacing.patch` empilha cortes igualmente espaçados no passo ajustado por mínimos quadrados, em vez da mediana das diferenças. Séries com posições arredondadas no cabeçalho, como 0,7 mm gravado em quatro casas, passam assim na conferência de 0,01 mm do adaptador. Séries com espaçamento irregular continuam com a mediana.
- `Engine/rds-dicom-rust-codecs.patch` decodifica com [DICOM-Rust](https://github.com/ThalesMMS/DICOM-Rust) (tag `v0.1.0`, Apache 2.0) os cortes que o dicom-rs do RDS não lê: JPEG 2000 e HTJ2K, JPEG-LS, JPEG com perdas de 12 bits e JPEG XL. Os cortes nativos, RLE, JPEG de 8 bits e JPEG lossless seguem pelo dicom-rs. Para JPEG 2000 e HTJ2K (.90, .91 e .201–.203), o FrameReader valida a estrutura, os metadados e os limites de descompressão antes de chamar o codec. Uma única tentativa com reinterpretação é admitida após `SignednessMismatch` no decodificador estrito, para um codestream sem sinal com componente único, precisão coerente com Bits Stored e Pixel Representation 1. O adaptador recusa a série se o volume estiver incompleto. A licença e os avisos ficam em `Engine/LICENSE.dicom-rust` e `Engine/NOTICES.dicom-rust`.
- `Engine/rds-metal-convolutions.patch` compila os kernels em MSL nas GPUs Apple (feature `metal` do Burn). As convoluções 3 × 3 × 3 passam ao `conv3d` do Burn, que usa GEMM implícito com instruções de matriz do Metal; os blocos com menos de 64 canais de saída recebem filtros nulos até 64, a quantidade mínima desses kernels. As convoluções transpostas continuam como multiplicação de matrizes. `RDS_GPU_HALF=1` executa a rede em meia precisão; no adaptador, ela é escolhida pelo dispositivo `gpu-half`, e o valor que vier do ambiente é ignorado.
- `Engine/rds-autotune-cache.patch` permite guardar o cache de autotune do cubecl numa pasta escolhida. O adaptador usa `cubecl-autotune/` dentro do diretório de pesos.
- `Scripts/` contém os comandos de build, instalação, provisionamento e teste de ponta a ponta sem o IsiX.

## Contrato local 1

O plugin cria um diretório temporário privado. O manifesto JSON identifica Study e Series Instance UID e lista os pares de SOP Instance UID e caminho de cada corte. O motor recebe o manifesto, o diretório de pesos, o backend escolhido e o diretório de saída como argumentos separados.

A tarefa bem-sucedida grava `seg.dcm` e `result.json`. O resultado identifica o estudo e a série de origem, a série derivada, modelo, backend efetivo e tempos de leitura, inferência e exportação. O plugin confere o contrato e os UIDs antes de chamar a importação e apaga a pasta temporária ao terminar. O SEG e os metadados são persistidos antes da importação, em pasta privada agrupada por estudo ou na pasta de trabalho escolhida pelo usuário. O painel de log mostra apenas eventos e tempos técnicos. Durante a inferência, o motor publica marcos conhecidos e contadores de submodelo e bloco no diretório temporário da tarefa. O plugin consulta esse arquivo enquanto o subprocesso roda.

O comando `warmup` executa o modelo em um volume sintético de 128³ voxels usando os pesos existentes. O Burn mede kernels candidatos para as formas de tensor encontradas e pode guardar as escolhas no cache. **Ajustar GPU** chama `warmup` na precisão selecionada. Após instalar pesos pelo painel com GPU selecionada, o plugin ajusta f32 e, quando disponível, f16. Em CPU, o ajuste fica disponível depois de selecionar GPU. Falha ou cancelamento interrompe a sequência e preserva pesos instalados e ajustes concluídos. O painel compartilha a exclusão de tarefas entre segmentação, instalação e ajuste. Fechar o painel cancela a tarefa e desvincula as atualizações da janela.

O dispositivo `gpu-half` roda as redes nnU-Net em meia precisão: pesos e ativações em f16, estatísticas da InstanceNorm em f32, logits lidos como f32 (o `RDS_GPU_HALF` desse patch, definido pelo adaptador a partir do argumento). Os demais motores ignoram a opção, e o catálogo informa em `halfPrecision` quais modelos a aceitam. A janela oferece **Meia precisão** só com GPU e esses modelos, desmarcada por padrão. O `result.json` informa a precisão usada em `precision`.

O comando `catalog` entrega ao Swift os modelos CT permitidos, agrupados em Anatomia geral, Abdome / pelve, Coluna, Tórax e Crânio. O adaptador resolve cada ID no catálogo fixado do RDS e informa o número de classes e os bytes que faltam baixar. O comando `provision` usa o carregador de cada família e inclui as dependências do modelo de recorte quando presentes. As instalações que compartilham cache são serializadas por um lock de arquivo. O download é explícito, leva apenas o ID do modelo e o diretório de pesos, e pode ser cancelado. A inferência continua local, com GPU Metal ou CPU por seleção explícita. A resolução indicada pertence à grade interna de inferência. O mapa resultante retorna à grade da TC de origem.

## Série de revisão opcional

A opção vem desmarcada. Quando marcada, o motor pode gerar um volume RGBA na mesma grade da TC, com janela fixa de partes moles e cores dos segmentos gravadas nos pixels. O motor valida posição, orientação e espaçamento contra os cabeçalhos DICOM de origem. O plugin confere o conjunto de SOP Instance UIDs do resultado, reconstrói a geometria a partir dessa grade e usa o SDK para gravar e importar uma série colorida derivada com a descrição `previewDescription` do motor. O sufixo identifica o modelo e, quando aplicável, a versão e a resolução. Modelos especializados usam a chave do catálogo. O motor abrevia o nome de origem para manter a descrição em até 64 caracteres DICOM. Para o SEG, o exportador copia os campos de associação do cabeçalho original que o IsiX usa na indexação, incluindo nome, ID e data de nascimento, além do UID do estudo. Depois de abrir o painel, a tarefa usa os UIDs da série selecionada e os arquivos da base, independentemente da janela do visualizador. Os pixels de revisão são temporários até a gravação da série pelo IsiX. O plugin envia os pixels ao SDK em lotes, com um único UID de revisão e números de instância contínuos. Depois de gravar todos os cortes, importa a série no estudo e pede ao IsiX que a abra. O atalho Control + Shift + R associa a TC aberta à última revisão dessa série na sessão.

### Memória na inferência

No macOS, o RDS usa um teto fixo de 3 GiB para o acumulador de escores. A necessidade sem divisão em faixas é `4 × classes do submodelo × profundidade do bloco × linhas × colunas` em bytes, usando as dimensões da grade reamostrada. O teto é comum a ambos os modelos. Fora das GPUs Apple, a convolução GPU usa um limite separado de 256 MiB para a matriz auxiliar de cada pedaço de saída. Nas GPUs Apple, as convoluções 3 × 3 × 3 não usam essa matriz, e o Burn aplica o preenchimento dentro do kernel, sem copiar a entrada. Os pesos, ativações e outros buffers usam alocações próprias. O pico de footprint medido por `time -l` descreve o processo, e o conjunto de trabalho recomendado pelo Metal descreve a GPU.

### Perfis anatômicos

Swift sugere o perfil a partir dos nomes DICOM e envia a seleção no manifesto para as variantes TotalSegmentator Total v2 e v3. O adaptador Rust resolve as classes no catálogo e usa `AutoModel::parts_holding` nos modelos multipartes. O mesmo filtro de rótulos alimenta a exportação SEG e a revisão colorida. As demais tarefas usam o perfil Completo e preservam suas classes próprias.
