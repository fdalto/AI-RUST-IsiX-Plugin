# Auditoria inicial dos repositórios

As fontes listadas em `Dependencies/upstream/` foram baixadas como arquivos para inspeção, sem histórico Git, e são ignoradas pelo Git. Elas ainda não foram compiladas nem testadas.

| Repositório | Situação |
| --- | --- |
| IsiXPluginTemplate | Cópia corresponde ao commit `0d16687901b903f67b1bc10de12685587bb1606a`. |
| Rust DICOM Station | CLI identificada em `examples/seg_cli.rs`. O HEAD consultado em 6 de dezembro de 2026 é `f99236cc15ff6783cb4f8a703be6b63901306d80`, mas a cópia local precisa ser comparada com esse commit. |
| DICOM-Swift | Cópia baixada; commit da cópia pendente de confirmação. |
| IsiX-DICOM-Viewer-macOS | Cópia baixada; commit da cópia pendente de confirmação. |
| TotalSegmentator | Cópia baixada para referência; commit pendente de confirmação. |
| TotalSegmentator-OsiriX-Horos-Plugin | Cópia baixada para referência; commit pendente de confirmação. |
| TotalSegmentator-MLX | Cópia baixada para referência; commit pendente de confirmação. |
| TotalSegmentator-Swift | Endereço público consultado retornou HTTP 404. A existência ou acesso privado não foi confirmado. |

## Evidências iniciais

O template inclui IsiXPluginKit API 1, kit 1.0.0 e interfaces para ARM64 e x86_64. Seu README informa que a edição da Mac App Store do IsiX não carrega plugins e descreve as capacidades `viewer.read`, `database.read` e `database.import`. Tarefas demoradas podem usar `context.startTask`.

O RDS contém uma implementação nativa em Rust de modelos TotalSegmentator. A CLI de exemplo aceita `total_fast`, recebe um diretório DICOM e um prefixo de saída, e declara suporte a `--device auto|gpu|cpu`. A máscara `.bin` usa rótulos u8 em ordem `Volume::data`. O arquivo JSON acompanha dimensões, espaçamento, origem, modelo e classes. A geometria completa precisa ser conferida antes de produzir DICOM SEG.

O código usa wgpu e seleciona Metal no macOS. Isso confirma a implementação disponível no código. A GPU efetiva e a execução offline ainda precisam de compilação e teste no Mac. Os pesos são provisionados separadamente sob demanda.

## Ambiente em 6 de dezembro de 2026

- macOS 27.2.1 em Apple Silicon ARM64.
- Xcode 27.2 e Swift 6.4.2 instalados, com licença aceita.
- Git 2.54.0 disponível.
- Rust 1.100.1 instalado para `aarch64-apple-darwin`.
- IsiX DICOM Viewer 6.1.2 detectado. A compatibilidade efetiva do SDK com esta instalação ainda precisa ser testada.

## Licenças

Os arquivos principais consultados indicam MIT para o template e RDS, e Apache 2.0 para DICOM-Swift e TotalSegmentator. Licenças dos pesos, dependências de terceiros e condições de distribuição precisam de revisão específica antes de empacotar.
