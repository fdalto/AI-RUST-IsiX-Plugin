# AI-RUST-IsiX-Plugin

Plugin de segmentação automática de tomografias para o visor DICOM **IsiX**. O motor [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) executa a inferência localmente no Mac, salva as máscaras como **DICOM SEG** e importa os resultados no estudo de origem. O plugin pode gerar uma segunda série com as máscaras coloridas sobre a TC para revisão lado a lado.

Projeto de pesquisa e validação técnica realizado pelo **Dr. Vitor Faeda Dalto, radiologista**.

## Exemplo em TC de abdome

![Corte axial da TC original à esquerda e série de revisão com a segmentação colorida do TotalSegmentator à direita](docs/images/totalsegmentator-abdome.png)

*Perfil Abdome / pelve do TotalSegmentator. A série de revisão à direita tem as cores gravadas nos pixels. O DICOM SEG é salvo separadamente com as máscaras e as referências aos cortes de origem.*

## Plataforma e modelos disponíveis

Requer **macOS 15 ou mais recente**, um **Mac com Apple Silicon (ARM64)** e uma edição do **IsiX com suporte a plugins**. A inferência roda em **GPU Apple Metal** ou **CPU**. A conexão é usada para instalar os pesos. Depois disso, os modelos instalados podem rodar offline.

O catálogo tem **30 opções para TC**, incluindo versões e resoluções do mesmo modelo.

| Categoria | Modelos e tarefas |
| --- | --- |
| **Anatomia geral** | TotalSegmentator v2 e v3 (6, 3 e 1,5 mm), v3 Small (3 e 1,5 mm), contorno corporal (6 e 1,5 mm), MONAI corpo inteiro (3 e 1,5 mm), CT-FM e VISTA-3D |
| **Abdome / pelve** | Segmentos hepáticos de Couinaud, vasos e tumores hepáticos, lesões hepáticas, VISTA-3D lesões, cistos renais, músculos abdominais, cavidades do tronco e implante de quadril |
| **Coluna** | Corpos vertebrais e discos, corpos vertebrais por nível |
| **Tórax** | Lobos pulmonares com Lungmask, vasos pulmonares e vias aéreas, derrames pleural e pericárdico, nódulos pulmonares |
| **Crânio** | Hemorragia intracerebral e partes dos ventrículos cerebrais |

As variantes Total v2 e v3 podem sugerir um perfil anatômico pela descrição do exame. O usuário pode escolher outro perfil antes de executar. As tarefas especializadas usam as classes próprias de cada modelo.

## Como usar

1. Siga o [guia de instalação](docs/INSTALL.md) para preparar as dependências, compilar e instalar o plugin.
2. Abra uma série de TC no visor 2D e selecione **Plugins → Outros → AI-RUST-IsiX-Plugin**.
3. Escolha a categoria e o modelo. Se necessário, clique em **Instalar pesos**. Selecione **GPU (Metal)** ou **CPU** e clique em **Executar segmentação**.
4. Use **Abrir revisão** ou pressione **Control + Shift + R** com a TC original em foco para reabrir a última série de revisão nessa sessão. Use **Mostrar SEG no Finder** para localizar o arquivo `seg.dcm`.

## Benchmarks locais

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

## Documentação

- [Instalação e testes](docs/INSTALL.md)
- [Arquitetura](ARCHITECTURE.md)
- [Estado atual](STATUS.md)
- [Roteiro](ROADMAP.md)
- [Decisões técnicas](DECISIONS.md)
- [Auditoria e catálogo do motor](docs/UPSTREAM_AUDIT.md)

## Créditos

Agradecimentos aos mantenedores dos projetos que forneceram a base técnica e as referências para esta integração.

- [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) — motor Rust de inferência e exportação DICOM SEG.
- [IsiXPluginTemplate](https://github.com/ThalesMMS/IsiXPluginTemplate) — SDK, estrutura do bundle e instalador de plugins.
- [IsiX DICOM Viewer para macOS](https://github.com/ThalesMMS/IsiX-DICOM-Viewer-macOS) — visualizador e integração das séries derivadas.
- [DICOM-Swift](https://github.com/ThalesMMS/DICOM-Swift) — referência para leitura e compatibilidade DICOM SEG.
- [TotalSegmentator](https://github.com/wasserth/TotalSegmentator) — modelos e pesos de segmentação anatômica.
- [TotalSegmentator para OsiriX/Horos](https://github.com/ThalesMMS/TotalSegmentator-OsiriX-Horos-Plugin) e [TotalSegmentator-MLX](https://github.com/ThalesMMS/TotalSegmentator-MLX) — referências de integração e de execução no Apple Silicon.
