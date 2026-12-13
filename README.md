# AI-RUST-IsiX-Plugin

<img src="docs/images/flag-england.svg" alt="Flag of England" width="20"> [English](#english) · [Português](#português)

## English

A plugin for automatic CT segmentation in the **IsiX** DICOM viewer. The [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) engine runs inference locally on the Mac, saves the masks as **DICOM SEG**, and imports the results into the source study. The plugin can also create a second series with color overlays on the CT for side-by-side review.

Research and technical validation project by **Dr. Vitor Faeda Dalto, radiologist**.

### Abdominal CT example

![Original axial CT slice on the left and the TotalSegmentator color review series on the right](docs/images/totalsegmentator-abdome.png)

*TotalSegmentator's Abdomen / Pelvis profile. The colors on the right are embedded in the review series pixels. The separate DICOM SEG file contains the masks and references to the source slices.*

### Platform and available models

Requires **macOS 15 or later**, an **Apple Silicon Mac (ARM64)**, and an **IsiX edition that supports plugins**. Inference can run on the **Apple GPU via Metal** or on the **CPU**. An internet connection is required to download model weights. Once installed, the models can run offline.

The engine reads CT slices uncompressed, in RLE, and in every JPEG family DICOM uses: baseline and 12-bit lossy JPEG, lossless JPEG, JPEG-LS, JPEG 2000 including HTJ2K, and JPEG XL.

The catalog offers **30 CT options**, including different versions and resolutions of the same model.

| Category | Models and tasks |
| --- | --- |
| **General anatomy** | TotalSegmentator v2 and v3 (6, 3, and 1.5 mm), v3 Small (3 and 1.5 mm), body outline (6 and 1.5 mm), MONAI whole body (3 and 1.5 mm), CT-FM, and VISTA-3D |
| **Abdomen / pelvis** | Couinaud liver segments, hepatic vessels and tumors, liver lesions, VISTA-3D lesions, renal cysts, abdominal muscles, trunk cavities, and hip implants |
| **Spine** | Vertebral bodies and discs, and vertebral bodies by spinal level |
| **Chest** | Lung lobes with Lungmask, pulmonary vessels and airways, pleural and pericardial effusions, and pulmonary nodules |
| **Head** | Intracerebral hemorrhage and subdivisions of the cerebral ventricles |

The Total v2 and v3 variants can suggest an anatomical profile based on the study description. You can select a different profile before running segmentation. Specialized tasks use their own model classes.

### Quick start

1. Follow the [installation guide in Portuguese](docs/INSTALL.md) to set up the dependencies, build, and install the plugin.
2. Open a CT series in the 2D viewer and select **AI-RUST-IsiX-Plugin** under **Plugins → Other** (**Outros** in Portuguese).
3. Choose a category, model and backend. Click **Instalar pesos** (Install weights) if needed. After downloading with GPU selected, the plugin tunes f32 and then f16 if the model supports it. With CPU selected, tuning is deferred. For weights already on disk, select **GPU (Metal)** and click **Ajustar GPU** (Tune GPU) to tune the selected precision offline. The default is f32. **Meia precisão** (Half precision) is optional for supported models and can change labels at structure boundaries. Tuning uses synthetic data and can take time on first use. Click **Cancelar** to interrupt it. Previously installed weights remain available.
4. To create a color review series, enable **Gerar série de revisão com overlay colorido** before clicking **Executar segmentação** (Run segmentation). The option is off by default. The series name ends in the model used, for example `_TotalSegmentator_v3_3mm` or `_MONAI_3mm`. Use **Abrir revisão** (Open review) or **Control + Shift + R** with the source CT in focus to reopen the latest review for that series in the current session. Use **Mostrar SEG no Finder** (Show SEG in Finder) to locate `seg.dcm`.

### Local benchmarks

Measured with version 1.7. The 1.8 results in [STATUS.md](STATUS.md#versão-18--desempenho-e-sintaxes-de-transferência) cover additional studies and configurations.

One run per model on an **Apple M4 with 24 GiB of unified memory**, using Metal and the same **183-slice abdomen / pelvis CT at 512 × 512**. Total time includes reading, inference, and export of the SEG and review pixels when output was available. Model weights were already installed, and inference ran offline. The timing excludes import into the IsiX interface.

| Model | Total time | Peak memory |
| --- | ---: | ---: |
| TotalSegmentator v2 · 3 mm | 25.34 s | 5.55 GiB |
| TotalSegmentator v3 · 3 mm | 25.12 s | 5.58 GiB |
| TotalSegmentator v3 Small · 3 mm | 41.44 s | 3.94 GiB |
| Liver segments (Couinaud) | 109.12 s | 7.84 GiB |
| Renal cysts | 69.07 s¹ | 7.64 GiB |
| Hepatic vessels and tumors | 131.94 s | 7.71 GiB |
| Liver lesions | 192.58 s | 8.86 GiB |
| Vertebral bodies and discs | 281.33 s | 7.82 GiB |
| Vertebral bodies by spinal level | 277.43 s | 8.80 GiB |
| MONAI whole body · 1.5 mm | 152.45 s | 6.22 GiB |

¹ The model returned an empty mask in this run. Timings apply to the tested series. The anatomical accuracy of the masks requires separate evaluation.

In a separate test using a publicly available subset of **24 slices**, **Total v2 · 1.5 mm** inference took **125.22 s** with the Abdomen / Pelvis profile and **315.45 s** with the Full profile. The [benchmark record](STATUS.md#benchmark-de-tc-em-apple-m4) details the outputs and pending tests.

### Documentation

The following project documents are in Portuguese.

- [Installation and testing](docs/INSTALL.md)
- [Architecture](ARCHITECTURE.md)
- [Project status](STATUS.md)
- [Roadmap](ROADMAP.md)
- [Upstream audit and model catalog](docs/UPSTREAM_AUDIT.md)

### Credits

Thanks to the maintainers of the projects that provided the technical foundation and references for this integration.

- [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) — Rust inference engine and DICOM SEG export.
- [DICOM-Rust](https://github.com/ThalesMMS/DICOM-Rust) — decoding of JPEG 2000, HTJ2K, JPEG-LS, 12-bit JPEG, and JPEG XL slices.
- [IsiXPluginTemplate](https://github.com/ThalesMMS/IsiXPluginTemplate) — SDK, bundle structure, and plugin installer.
- [IsiX DICOM Viewer for macOS](https://github.com/ThalesMMS/IsiX-DICOM-Viewer-macOS) — viewer and integration of derived series.
- [DICOM-Swift](https://github.com/ThalesMMS/DICOM-Swift) — reference implementation for reading DICOM SEG and checking compatibility.
- [TotalSegmentator](https://github.com/wasserth/TotalSegmentator) — anatomical segmentation models and weights.
- [TotalSegmentator for OsiriX/Horos](https://github.com/ThalesMMS/TotalSegmentator-OsiriX-Horos-Plugin) and [TotalSegmentator-MLX](https://github.com/ThalesMMS/TotalSegmentator-MLX) — references for integration and execution on Apple Silicon.

---

## Português

[↑ English](#english)

Plugin de segmentação automática de tomografias para o visor DICOM **IsiX**. O motor [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) executa a inferência localmente no Mac, salva as máscaras como **DICOM SEG** e importa os resultados no estudo de origem. O plugin pode gerar uma segunda série com as máscaras coloridas sobre a TC para revisão lado a lado.

Projeto de pesquisa e validação técnica realizado pelo **Dr. Vitor Faeda Dalto, radiologista**.

### Exemplo em TC de abdome

![Corte axial da TC original à esquerda e série de revisão com a segmentação colorida do TotalSegmentator à direita](docs/images/totalsegmentator-abdome.png)

*Perfil Abdome / pelve do TotalSegmentator. A série de revisão à direita tem as cores gravadas nos pixels. O DICOM SEG é salvo separadamente com as máscaras e as referências aos cortes de origem.*

### Plataforma e modelos disponíveis

Requer **macOS 15 ou mais recente**, um **Mac com Apple Silicon (ARM64)** e uma edição do **IsiX com suporte a plugins**. A inferência roda em **GPU Apple Metal** ou **CPU**. A conexão é usada para instalar os pesos. Depois disso, os modelos instalados podem rodar offline.

O motor lê cortes de TC sem compressão, em RLE e em todas as famílias JPEG do DICOM: JPEG baseline e com perdas de 12 bits, JPEG lossless, JPEG-LS, JPEG 2000 inclusive HTJ2K, e JPEG XL.

O catálogo tem **30 opções para TC**, incluindo versões e resoluções do mesmo modelo.

| Categoria | Modelos e tarefas |
| --- | --- |
| **Anatomia geral** | TotalSegmentator v2 e v3 (6, 3 e 1,5 mm), v3 Small (3 e 1,5 mm), contorno corporal (6 e 1,5 mm), MONAI corpo inteiro (3 e 1,5 mm), CT-FM e VISTA-3D |
| **Abdome / pelve** | Segmentos hepáticos de Couinaud, vasos e tumores hepáticos, lesões hepáticas, VISTA-3D lesões, cistos renais, músculos abdominais, cavidades do tronco e implante de quadril |
| **Coluna** | Corpos vertebrais e discos, corpos vertebrais por nível |
| **Tórax** | Lobos pulmonares com Lungmask, vasos pulmonares e vias aéreas, derrames pleural e pericárdico, nódulos pulmonares |
| **Crânio** | Hemorragia intracerebral e partes dos ventrículos cerebrais |

As variantes Total v2 e v3 podem sugerir um perfil anatômico pela descrição do exame. O usuário pode escolher outro perfil antes de executar. As tarefas especializadas usam as classes próprias de cada modelo.

### Como usar

1. Siga o [guia de instalação](docs/INSTALL.md) para preparar as dependências, compilar e instalar o plugin.
2. Abra uma série de TC no visor 2D e selecione **Plugins → Outros → AI-RUST-IsiX-Plugin**.
3. Escolha a categoria, o modelo e o backend. Se necessário, clique em **Instalar pesos**. Com GPU selecionada, depois do download o plugin ajusta f32 e, se o modelo oferecer suporte, f16. Com CPU selecionada, o ajuste é adiado. Para pesos já disponíveis, selecione **GPU (Metal)** e clique em **Ajustar GPU** para ajustar offline a precisão selecionada. O padrão é f32. **Meia precisão** é opcional nos modelos compatíveis e pode mudar rótulos nas bordas das estruturas. O ajuste usa dados sintéticos e pode demorar na primeira vez. Use **Cancelar** para interrompê-lo. Os pesos instalados ficam disponíveis.
4. Para gerar a revisão colorida, marque **Gerar série de revisão com overlay colorido** antes de clicar em **Executar segmentação**. A opção vem desmarcada. O nome da série termina com o modelo usado, como `_TotalSegmentator_v3_3mm` ou `_MONAI_3mm`. Use **Abrir revisão** ou pressione **Control + Shift + R** com a TC original em foco para reabrir a última revisão dessa série na sessão. Use **Mostrar SEG no Finder** para localizar `seg.dcm`.

### Benchmarks locais

Medido na versão 1.7. Os resultados da 1.8 em [STATUS.md](STATUS.md#versão-18--desempenho-e-sintaxes-de-transferência) cobrem outros estudos e configurações.

Uma execução por modelo em **Apple M4 com 24 GiB de memória unificada**, usando Metal e a mesma **TC de abdome / pelve com 183 cortes de 512 × 512**. O tempo total inclui leitura, inferência e exportação do SEG e dos pixels de revisão quando houve saída. Os pesos já estavam instalados e a inferência ocorreu offline. A medição exclui a importação na interface do IsiX.

| Modelo | Tempo total | Pico de memória |
| --- | ---: | ---: |
| TotalSegmentator v2 · 3 mm | 25,34 s | 5,55 GiB |
| TotalSegmentator v3 · 3 mm | 25,12 s | 5,58 GiB |
| TotalSegmentator v3 Small · 3 mm | 41,44 s | 3,94 GiB |
| Segmentos hepáticos (Couinaud) | 109,12 s | 7,84 GiB |
| Cistos renais | 69,07 s¹ | 7,64 GiB |
| Vasos e tumores hepáticos | 131,94 s | 7,71 GiB |
| Lesões hepáticas | 192,58 s | 8,86 GiB |
| Corpos vertebrais e discos | 281,33 s | 7,82 GiB |
| Corpos vertebrais por nível | 277,43 s | 8,80 GiB |
| MONAI corpo inteiro · 1,5 mm | 152,45 s | 6,22 GiB |

¹ O modelo retornou uma máscara vazia nesse teste. Os tempos descrevem o desempenho nas séries testadas. A avaliação anatômica das máscaras é uma etapa separada.

Em outro ensaio, sobre um recorte público de **24 cortes**, a inferência do **Total v2 · 1,5 mm** levou **125,22 s** com o perfil Abdome / pelve e **315,45 s** com o perfil Completo. O [registro de benchmark](STATUS.md#benchmark-de-tc-em-apple-m4) detalha as saídas e os testes pendentes.

### Documentação

- [Instalação e testes](docs/INSTALL.md)
- [Arquitetura](ARCHITECTURE.md)
- [Estado atual](STATUS.md)
- [Roteiro](ROADMAP.md)
- [Auditoria e catálogo do motor](docs/UPSTREAM_AUDIT.md)

### Créditos

Agradecimentos aos mantenedores dos projetos que forneceram a base técnica e as referências para esta integração.

- [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) — motor Rust de inferência e exportação DICOM SEG.
- [DICOM-Rust](https://github.com/ThalesMMS/DICOM-Rust) — decodificação dos cortes em JPEG 2000, HTJ2K, JPEG-LS, JPEG de 12 bits e JPEG XL.
- [IsiXPluginTemplate](https://github.com/ThalesMMS/IsiXPluginTemplate) — SDK, estrutura do bundle e instalador de plugins.
- [IsiX DICOM Viewer para macOS](https://github.com/ThalesMMS/IsiX-DICOM-Viewer-macOS) — visualizador e integração das séries derivadas.
- [DICOM-Swift](https://github.com/ThalesMMS/DICOM-Swift) — referência para leitura e compatibilidade DICOM SEG.
- [TotalSegmentator](https://github.com/wasserth/TotalSegmentator) — modelos e pesos de segmentação anatômica.
- [TotalSegmentator para OsiriX/Horos](https://github.com/ThalesMMS/TotalSegmentator-OsiriX-Horos-Plugin) e [TotalSegmentator-MLX](https://github.com/ThalesMMS/TotalSegmentator-MLX) — referências de integração e de execução no Apple Silicon.
