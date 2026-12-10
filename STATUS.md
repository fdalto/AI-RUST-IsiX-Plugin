# Estado atual

Atualizado em 10 de dezembro de 2026. O projeto está na Etapa 1.

## Implementação

- Bundle Swift com menu, janela, seleção de backend, validação da TC, cancelamento e importação pelo SDK.
- Adaptador Rust com provisionamento, validação física da série e geração de DICOM SEG binário.
- Scripts de build, assinatura local, instalação, provisionamento e teste com TC anonimizada.

## Verificado

- Bundle Release ARM64 compilado com Xcode 27.2. Passou na verificação estática do template IsiXPluginKit API 1.
- CLI de referência `seg_cli` e adaptador Rust compilados em Release ARM64 a partir da cópia RDS 0.12.13. O catálogo da CLI confirma `total_fast`, TC, 117 classes e indicação Apache 2.0.
- Três testes sintéticos do motor passaram. Cobrem ordenação oblíqua, rejeição de deslocamento e inversão, e reabertura do SEG binário com quadros fora de fronteira de byte.
- Pesos de `total_fast` baixados e convertidos pelo RDS em `build/models/`. O comando `status` respondeu `ready: true` e os checksums locais passaram.
- Bundle, motor e pesos instalados no perfil local. O motor instalado confirmou a disponibilidade dos pesos.
- O teste com uma fase de TC anonimizada da coleção TCIA 4D-Lung gerou DICOM SEG em CPU (10 threads). Foram 37,63 s no total, 37,34 s de inferência e 0,13 s de exportação. Esse teste concorria com outra execução e serve como verificação funcional.

- O mesmo teste gerou DICOM SEG em GPU Apple M4 via Metal com acesso à rede bloqueado por `sandbox-exec`. Foram 20,28 s no total, 20,06 s de inferência, 0,11 s de exportação, RSS máximo de 2.282.504.192 bytes e pico de footprint de 6.337.988.960 bytes. As duas execuções nativas usaram o cache local provisionado.

## Pendências de aceitação

- Abrir o IsiX 6.1.2 com a versão 1.1 instalada, confirmar o carregamento do bundle e validar visualmente o resultado importado em múltiplos planos, incluindo lateralidade.
- Exercitar cancelamento e troca de exame dentro do host, recuperação de arquivos temporários após encerramento abrupto e distribuição assinada.
- Confirmar as condições de redistribuição de um pacote que inclua pesos.

Veja a [auditoria upstream](docs/UPSTREAM_AUDIT.md) e as [instruções locais](docs/INSTALL.md).

A amostra usada no teste funcional veio da coleção pública [TCIA 4D-Lung](https://doi.org/10.7937/K9/TCIA.2016.ELN8YGLE), distribuída com o RDS. Os tempos representam uma série e uma execução observada por backend.

## Atualização 1.1 — verificação no visualizador

- Um teste informado pelo usuário confirmou execução Metal e retorno da importação no IsiX em 21 s, sem exibição da máscara. A versão 1.0 descartava a cópia de trabalho do SEG após enviar o arquivo à base.
- A 1.1 guarda o SEG e os metadados antes da importação, acrescenta o log no painel e oferece a série de revisão com overlay colorido e botão **Abrir revisão**. O fluxo alternativo de importação pelo painel **Superfícies SEG** fica descrito na janela.
- O exportador adiciona Tracking UID por segmento e comprimentos definidos para sequências e itens. A recompilação ARM64 e os três testes de geometria e reabertura do RDS passaram.
- Na TC anonimizada de referência, o decodificador do IsiX leu 90 segmentos e 2.993 quadros com referências de origem. O teste conferiu também as cores, o tamanho em bytes e os metadados geométricos da revisão RGBA de 133 cortes.
- Bundle 1.1 e motor atualizados após o encerramento do IsiX. A assinatura do bundle foi verificada e o motor retornou `ready: true` para os pesos locais. A abertura da série de revisão e a inspeção visual da máscara dentro do IsiX continuam pendentes.

## Correção 1.1.1 — referência ao visualizador

- Na 1.1, o painel guardava uma referência fraca ao objeto do SDK que representa o visualizador. O teste do usuário mostrou a mensagem “O visualizador da série foi fechado” antes de iniciar o motor, apesar de a TC estar aberta.
- A 1.1.1 usa os UIDs selecionados ao abrir o painel, consulta os cortes na base e monta a série de revisão a partir da geometria DICOM validada pelo motor. O build Release ARM64 passou na verificação do SDK. A 1.1.1 foi instalada após o encerramento do IsiX. A assinatura do bundle e a disponibilidade dos pesos foram verificadas. O teste da correção no IsiX segue pendente.

## Versão 1.2 — revisão automática e atalho

- Na 1.1.1, o teste do usuário confirmou a importação do SEG na base do IsiX em 21 s. O IsiX reportou 8.739 registros na série SEG e nenhuma falha. A série de revisão foi interrompida pelo limite anterior de 256 MiB.
- A 1.2 grava os cortes da revisão em lotes, importa uma única série no estudo de origem e pede ao IsiX que a abra automaticamente. O atalho **Control + Shift + R** na TC de origem reabre a última revisão dessa série na sessão.
- A 1.2 foi instalada no perfil local com pesos disponíveis. Passaram os quatro testes Rust, incluindo a gravação de uma revisão de 257 MiB. Uma TC anonimizada de 133 cortes gerou SEG aceito pelo decodificador do IsiX e RGBA com UID separado para a revisão. A abertura automática e o atalho ainda precisam ser exercitados na interface do IsiX.

## Correção 1.2.1 — nome da revisão e vínculo do SEG

- O teste de 457 cortes na 1.2 abriu a revisão colorida e indexou o SEG em uma linha separada. No IsiX, a importação cruza o UID do estudo com uma chave do paciente. O exportador anterior deixava a data de nascimento vazia e gerava valores de estudo que podiam divergir do original.
- A 1.2.1 preserva os campos de identificação e estudo a partir do cabeçalho DICOM. A revisão recebe o nome DICOM da série de origem seguido de `_TotalSegmentator`, preservando o sufixo dentro do limite do campo DICOM.
- Build do plugin e do motor, quatro testes Rust e leitura de um SEG anonimizado pelo decodificador do IsiX passaram. O teste de reabertura também conferiu o nome derivado e campos sintéticos de identificação, inclusive caracteres Unicode. O instalador encontrou o IsiX em uso. O agrupamento visual do novo SEG ainda precisa ser confirmado no aplicativo.

## Versão 1.2.2 — acesso à pasta do SEG

- O botão **Copiar pasta do SEG** fica disponível quando há um resultado salvo. No seletor nativo, o usuário pode usar **⌘⇧G**, colar a pasta e selecionar `seg.dcm`.
- O SDK público não expõe o painel nativo **Superfícies SEG** nem a abertura do seletor com pasta predefinida. O build Release ARM64 da 1.2.2 passou na verificação do SDK. O IsiX estava em uso e a instalação e o teste do botão na interface seguem pendentes.

## Versão 1.3 — ordem dos quadros e modelo CT de 1,5 mm

- A mensagem “The SEG planes are coincident or unordered” foi localizada na verificação da ordem espacial do IsiX, posterior às checagens de identidade e referências. A exportação binária passou a intercalar segmentos por plano, preservando os pixels, a posição e o SOP de origem de cada quadro.
- Os cinco testes Rust passaram, incluindo um caso sintético com segmentos esparsos que exercita a ordem dos planos. Uma TC anonimizada com o modelo de 3 mm gerou 90 segmentos e 2.993 quadros referenciados. O decodificador do IsiX retornou 133 planos em ordem espacial e a verificação reproduziu o critério de monotonicidade do painel.
- O seletor oferece **Rápido · 3 mm** e **Alta resolução · 1,5 mm**. Os cinco pesos de alta resolução foram provisionados, passaram na checagem local de integridade e o motor confirmou os dois modelos disponíveis.
- A versão 1.3 foi instalada com assinatura verificada. A importação visual no painel Superfícies SEG com a TC do usuário segue pendente.
- O teste completo de inferência de 1,5 mm em Metal foi interrompido a pedido do usuário após a hibernação do Mac. O provisionamento e a instalação já estavam concluídos. A validação de ponta a ponta de 1,5 mm permanece pendente.

## Auditoria 1.3.1 — pesos e latência de 1,5 mm

- Após o cancelamento e encerramento do IsiX, a inspeção encontrou zero motores do plugin ativos. Nenhum processo precisou ser encerrado.
- Os dez arquivos do modelo de 1,5 mm passaram na verificação SHA-256. Os cinco arquivos Safetensors tinham cabeçalhos, formas e tamanhos consistentes. Os cinco planos declararam grade isotrópica de 1,5 mm e blocos de 128 × 128 × 128.
- A comparação em Metal com rede bloqueada usou os mesmos 24 cortes de uma TC pública anonimizada, com instrumentação do RDS. O modelo de 3 mm levou 9,6 s de inferência em 4 janelas. O de 1,5 mm levou 300,2 s em 80 janelas, com 297,4 s na rede e leitura dos resultados da GPU, 1,1 s para ler, preparar e carregar os pesos, e pico de footprint de 12.223.451.288 bytes. A compilação da 1.3.1 ocorreu durante parte do teste. Ambos os SEG passaram pelo decodificador do IsiX com 24 planos em ordem espacial. O teste é um diagnóstico de desempenho da amostra e não estima a duração do estudo de 457 cortes.
- A 1.3.1 foi instalada com assinatura verificada e disponibiliza no painel os marcos e os contadores de submodelo e bloco publicados pelo RDS. A emissão dos contadores de bloco e do retorno à grade foi confirmada no motor 1.3.1 instalado. A exibição desses eventos no IsiX continua pendente de teste.

## Repetição sem perfilador — tempo e memória

- No mesmo conjunto público anonimizado de 24 cortes de 512 × 512, com rede bloqueada, um motor por vez e sem instrumentação `RDS_AUTOSEG_TIMES`, a 1.3.1 mediu 12,40 s de inferência e 5.074.781.696 bytes de pico de footprint no modelo de 3 mm. O modelo de 1,5 mm mediu 315,45 s e 11.196.075.488 bytes. Ambos usaram Apple M4 via Metal.
- Os planos e os pesos confirmam 4 blocos no modelo de 3 mm (grade SAR 24 × 167 × 167, bloco 112 × 112 × 128) e 16 por submodelo no de 1,5 mm (grade 48 × 333 × 333, bloco 128 × 128 × 128), totalizando 80. O maior acumulador estimado é 1.406 MiB e 1.462 MiB, respectivamente, abaixo do teto de 3 GiB. A confirmação de 4 e 80 blocos no teste instrumentado coincide com a previsão sem divisão em faixas.
- O Metal reportou 19.069.665.280 bytes como conjunto de trabalho recomendado no M4 com 24 GiB. O macOS registrou zero operações de swap na execução. O teto do acumulador não explica a diferença nesta amostra. O limite auxiliar de 256 MiB por pedaço de convolução pertence a outro estágio e não foi alterado nem comparado em A/B.

## Versão 1.4 — perfis anatômicos

- O painel sugere Crânio, Abdome / pelve, Tórax ou Coluna com base na descrição da série e do estudo. Descrições sem região reconhecida ou com regiões conflitantes sugerem Completo. O usuário pode trocar o perfil antes da execução.
- Em 1,5 mm o catálogo resolve as redes necessárias para o perfil e pula as demais. O filtro de rótulos vale para SEG e revisão colorida nas duas resoluções. Em 3 mm, a rede única executa integralmente antes do filtro.
- A 1.4 foi instalada com assinatura verificada. Seis testes Rust e sete descrições sintéticas de teste para o seletor passaram. A seleção automática no painel ainda precisa ser exercitada no IsiX.
- O teste offline em Metal aplicou Abdome / pelve aos mesmos 24 cortes públicos usados na comparação anterior. Foram executadas redes `organs` e `cardiac` em 125,22 s de inferência, contra 315,45 s para Completo na execução anterior. O decodificador do IsiX leu o SEG filtrado em 24 planos. A amostra é torácica e esse ensaio verifica o caminho técnico e o custo das redes, sem avaliar a cobertura do perfil em uma TC abdominal.

## Inventário para ampliar o catálogo

- A auditoria registrou 81 entradas automáticas no RDS fixado, confirmadas pelo executável de referência. São 49 entradas Apache-2.0, 2 NVIDIA Open Model License, 17 com licença TotalSegmentator e 13 sob licenças não comerciais. Também foram registrados os modos interativos, os checkpoints próprios e o TotalSynth.
- Para testar outras tarefas automáticas de TC, o adaptador precisa se basear no catálogo de modelos, no provisionamento e nas classes de cada tarefa. A RM requer validação da modalidade, geometria e classe SOP da fonte no SEG. Os modelos interativos recebem prompts ou uma máscara inicial, e a TC sintética gera outra série de imagens.

## Versões 1.5 e 1.6 — catálogo e provisionamento de TC

- A versão 1.5 agrupou 24 modelos de anatomia geral, abdome / pelve e coluna. A versão 1.6 acrescentou seis modelos de tórax e crânio e está instalada com assinatura verificada. As 30 entradas incluem os 16 modelos CT da seleção prioritária. Os modelos de RM seguem em uma frente própria de validação.
- O painel indica a disponibilidade, o número de classes e a estimativa de download de cada modelo. **Instalar pesos** provisiona os pesos e as dependências da tarefa a partir das fontes do RDS. Os perfis anatômicos se aplicam às variantes Total v2/v3. Os outros modelos preservam suas classes.
- O build Swift e os sete testes do adaptador Rust passaram. O teste offline em Apple M4/Metal com a TC pública validou os DICOM SEG, as referências e os pixels de revisão de Couinaud (40 cortes), corpos vertebrais e discos, Total v3 3 mm e MONAI 3 mm (24 cortes cada).

### Benchmark de TC em Apple M4

O benchmark usou uma cópia local da TC de abdome e pelve de 183 cortes de 512 × 512, com identificadores substituídos, pixels e geometria preservados. Cada modelo executou uma vez, com perfil Completo, pesos disponíveis, rede bloqueada e backend Metal. O tempo total inclui a leitura, a inferência e a geração de SEG e pixels de revisão quando houve saída. O pico de memória é o footprint reportado por `time -l`. As medições avaliam desempenho e compatibilidade da exportação.

| Modelo | Total (s) | Inferência (s) | Pico (GiB) | Saída |
| --- | ---: | ---: | ---: | --- |
| Total v2 3 mm | 25,34 | 24,84 | 5,55 | 77 segmentos validados |
| Total v3 3 mm | 25,12 | 24,62 | 5,58 | 76 segmentos validados |
| Segmentos hepáticos (Couinaud) | 109,12 | 108,68 | 7,84 | 8 segmentos validados |
| Cistos renais | 69,07 | — | 7,64 | Máscara vazia |
| Corpos vertebrais e discos | 281,33 | 280,88 | 7,82 | 2 segmentos validados |
| Corpos vertebrais por nível | 277,43 | 276,95 | 8,80 | 10 segmentos validados |
| Total v3 Small 3 mm | 41,44 | 40,81 | 3,94 | 76 segmentos validados |
| Vasos e tumores hepáticos | 131,94 | 131,51 | 7,71 | 1 segmento validado |
| Lesões hepáticas | 192,58 | 192,15 | 8,86 | 1 segmento validado |
| MONAI corpo inteiro 1,5 mm | 152,45 | 151,92 | 6,22 | 78 segmentos validados |

A sessão de medição foi interrompida antes de registrar um tempo para CT-FM e para os modelos de tórax e crânio. As contagens de segmentos verificam a leitura dos arquivos pelo decodificador do IsiX. A qualidade anatômica das saídas requer avaliação própria.

## Versão 1.7 — AI-RUST-IsiX-Plugin

- O nome aparece na janela e no comando **Plugins → Outros → AI-RUST-IsiX-Plugin**. A série ativa continua sendo a fonte da inferência. A atualização usa a identidade do bundle, o cache e a pasta de resultados já existentes.
- O README inclui o catálogo de TC, as medições concluídas no M4 e o exemplo de revisão colorida do perfil Abdome / pelve.
- O build ARM64 da versão 1.7 passou na verificação de bundle do SDK. O instalador encontrou o IsiX em execução. A troca da instalação local fica pendente até encerrar o visualizador.
- As decisões internas são mantidas em arquivo local. A documentação pública registra a plataforma e o hardware de referência usados nos benchmarks.
- O README público reúne o guia em inglês e a versão em português, com navegação entre os idiomas.

## Versão 1.8 — desempenho e sintaxes de transferência

- **GPU Apple.** Os kernels passam a ser compilados em MSL, e as convoluções 3 × 3 × 3 usam o GEMM implícito do Burn com instruções de matriz do Metal (`Engine/rds-metal-convolutions.patch`). Os blocos de 32 canais recebem filtros nulos até 64, o mínimo desses kernels. As convoluções transpostas continuam como multiplicação de matrizes. Os rótulos são idênticos aos da 1.7, voxel a voxel, em duas TCs públicas, a 3 e a 1,5 mm: Cenovix (361 cortes) e Pelvix (355 cortes de 0,7 mm).
- **Sintaxes de transferência.** Os cortes que o dicom-rs do RDS não lê passam pelo DICOM-Rust (`Engine/rds-dicom-rust-codecs.patch`). A Cenovix como foi publicada, em JPEG 2000 (`.4.91`, 12 bits), antes recusada, gera os mesmos rótulos da cópia sem compressão.
- **Espaçamento arredondado.** A Pelvix grava 0,7 mm com quatro casas decimais. A mediana das diferenças acumulava 0,014 mm de erro no último corte, e o adaptador recusava a série por geometria. O passo ajustado por mínimos quadrados (`Engine/rds-slice-spacing.patch`) dá os mesmos rótulos da cópia com posições exatas.
- **Primeiro uso.** Com o cache de kernels vazio, a primeira inferência de 3 mm levava cerca de 35 s a mais. O comando `warmup` faz essas medições depois de **Instalar pesos** e em `Scripts/provision-models.sh`, e o cache fica em `models/cubecl-autotune/` (`Engine/rds-autotune-cache.patch`). Num cache vazio, o aquecimento do modelo de 3 mm levou 37,8 s em f32 e 25,2 s em f16; o de 1,5 mm, em seguida, 8,5 s e 7,3 s. A primeira segmentação depois disso levou 1,03 s de inferência em f32 e 0,87 s em f16 a 3 mm, e 11,1 s em f16 a 1,5 mm.
- **Série de revisão desmarcada por padrão.** Ela acrescentava de 10 a 11 s por execução no IsiX.
- **Mensagem de erro.** Um corte ilegível passava como erro de geometria. Agora o motor sai com o código de série.
- **Meia precisão.** Opção da janela, desmarcada por padrão, oferecida com GPU e modelos nnU-Net (dispositivo `gpu-half` do motor). Pesos e ativações vão em f16; as estatísticas da InstanceNorm, em f32, e os logits são lidos como f32. Na Cenovix a 1,5 mm, a inferência cai para 11,09–11,59 s, com pico de 5,2–5,5 GiB, contra 15,84–17,22 s e 6,3 GiB em f32; a 3 mm, quase não muda (0,87–1,34 s). Os rótulos mudam nas bordas: Dice médio 0,9997 e mínimo 0,9974 contra f32, medido só no TotalSegmentator v2 a 1,5 mm, na Cenovix. A 3 mm e nos outros modelos nnU-Net os rótulos também mudam, mas o Dice não foi medido.

### Medições no Apple M4 Pro

Motor sozinho, Metal, cache de kernels preenchido, duas execuções alternadas por célula. Tempo de inferência e pico de footprint de `time -l`.

| TC | Modelo | 1.7 | 1.8 |
| --- | --- | ---: | ---: |
| Cenovix, 361 cortes | 3 mm | 1,57–1,68 s · 4,99 GiB | 1,02–1,12 s · 3,84 GiB |
| Cenovix | 1,5 mm | 30,46–30,86 s · 9,97–10,25 GiB | 15,84–17,22 s · 6,32–6,33 GiB |
| Pelvix, 355 cortes de 0,7 mm | 3 mm | recusada; 2,78–2,79 s · 5,22 GiB na cópia com posições exatas | 1,61–1,62 s · 4,05 GiB |
| Pelvix | 1,5 mm | recusada; 59,81–60,06 s · 10,25–10,27 GiB na cópia com posições exatas | 30,92–32,01 s · 6,63–6,65 GiB |

No IsiX, do clique em **Executar segmentação** ao fim da importação do SEG, com a série de revisão desmarcada:

| TC | Modelo | 1.7, padrão (com revisão) | 1.7, sem revisão | 1.8, padrão (sem revisão) | 1.8, com revisão |
| --- | --- | ---: | ---: | ---: | ---: |
| Cenovix | 3 mm | 14,95–15,80 s | 4,47–4,73 s | 4,07–4,52 s | 14,23 s |
| Cenovix | 1,5 mm | 44,72–45,34 s | 33,72 s | 19,19–19,33 s | 29,44 s |
| Pelvix | 3 mm | recusada (geometria) | recusada | 4,07–4,21 s | — |
| Pelvix | 1,5 mm | recusada (geometria) | recusada | 33,69–33,75 s | — |
| Cenovix em JPEG 2000 | 3 mm | recusada (série ilegível) | recusada | 4,30 s | — |
| Cenovix em JPEG 2000 | 1,5 mm | recusada (série ilegível) | recusada | 19,51 s | — |

Com **Meia precisão** marcada, a Cenovix levou 3,73–4,20 s a 3 mm e 14,17–14,46 s a 1,5 mm. Na mesma sessão, a execução de controle em f32 a 3 mm levou 3,99 s: a 3 mm, a diferença no app fica dentro da variação.

A 3 mm, o motor responde por cerca de 1,7 s do total (leitura 0,23 s, inferência 1,2 s, exportação 0,25 s); o restante é a importação do SEG binário de 7.185 quadros e a abertura no IsiX.

### Verificado

- `Scripts/build-engine.sh` e `Scripts/build-engine.sh test` com `--locked`: 7 testes do adaptador passaram. `Scripts/build-plugin.sh` passou na verificação do template.
- Testes do RDS: passo ajustado em série uniforme e mediana em série irregular; série sintética em JPEG 2000, HTJ2K, JPEG-LS, JPEG lossless, JPEG XL e RLE com o mesmo volume da série nativa; JPEG 2000 sem sinal num corte com sinal; JPEG de 12 bits com perdas próximo da série sem compressão. O teste de GPU contra CPU passou nos caminhos `implicit`, `gemm` e `direct` e em meia precisão.
- No IsiX de desenvolvimento, com perfil isolado: as execuções da tabela acima, com DICOM SEG importado em todas; e o botão **Instalar pesos** com um motor de teste que declara os pesos de 3 mm ausentes, que chamou `provision`, mostrou «Ajustando os kernels da GPU…», chamou `warmup` em `gpu` e em `gpu-half` e terminou com «Pesos instalados». A caixa **Meia precisão** ficou habilitada com GPU e TotalSegmentator, e desabilitada com CPU e com Lungmask.

### Pendências

- Medir num Mac com GPU de outra geração (M1 a M3). O caminho novo depende das instruções de matriz do Metal, presentes desde o M1, e cada GPU faz suas próprias medições de kernels.
- Com pesos instalados antes da 1.8, **Instalar pesos** fica desabilitado e não há aquecimento pela janela: a primeira execução em cada precisão faz as medições (cerca de 35 s a mais a 3 mm, 31 s a 1,5 mm em f16). `Scripts/provision-models.sh` aquece as duas.
- JPEG 2000 Part 2 de quadro único (`.92`/`.93`) não é decodificado pelo DICOM-Rust 0.1.0.
- O SEG binário tem um quadro por segmento e corte com máscara (7.185 na Cenovix a 3 mm). A importação no IsiX responde pela maior parte do tempo que resta a 3 mm.
