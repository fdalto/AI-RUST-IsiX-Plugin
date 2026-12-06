# Auditoria preliminar dos repositórios

As fontes abaixo foram baixadas como arquivos de código em 4 de dezembro de 2026 e extraídas em `Dependencies/upstream/`. São cópias para inspeção, sem histórico Git. Ainda não foram compiladas nem testadas.

| Repositório | Diretório local | Situação |
| --- | --- | --- |
| ThalesMMS/IsiXPluginTemplate | `IsiXPluginTemplate` | Extraído do commit `0d16687901b903f67b1bc10de12685587bb1606a` |
| alexprotom/rust-dicom-station | `rust-dicom-station` | Extraído; commit da cópia precisa ser recuperado ou fixado novamente |
| ThalesMMS/DICOM-Swift | `DICOM-Swift` | Extraído; commit pendente de confirmação |
| ThalesMMS/IsiX-DICOM-Viewer-macOS | `IsiX-DICOM-Viewer-macOS` | Extraído; commit pendente de confirmação |
| wasserth/TotalSegmentator | `TotalSegmentator` | Extraído; commit pendente de confirmação |
| ThalesMMS/TotalSegmentator-OsiriX-Horos-Plugin | `TotalSegmentator-OsiriX-Horos-Plugin` | Extraído; commit pendente de confirmação |
| ThalesMMS/TotalSegmentator-MLX | `TotalSegmentator-MLX` | Extraído; commit pendente de confirmação |
| ThalesMMS/TotalSegmentator-Swift | — | Página pública retornou HTTP 404 em 5 de dezembro de 2026. A existência ou acesso privado não foi confirmado. |

O Git ainda não estava instalado na última verificação. Após a instalação do Xcode, obter clones com commits registrados e confirmar as versões antes de usar estas fontes como dependências reproduzíveis. As cópias locais estão excluídas do controle de versão do projeto por `.gitignore`.

## Primeiras evidências

- O template inclui IsiXPluginKit API 1, kit 1.0.0 e interfaces ARM64 e x86_64. Seu README indica que a edição da Mac App Store não carrega plugins. O SDK incluído corresponde à versão 6.0.8 do IsiX.
- O exemplo `rust-dicom-station/examples/seg_cli.rs` descreve uma CLI de desenvolvimento para segmentação. Declara modelo `total_fast`, seleção `auto|gpu|cpu` e saídas `.bin` de rótulos u8 e `.json` com metadados. O comportamento real, a geometria completa, o backend e a possibilidade de uso offline ainda precisam ser verificados executando o programa.
- Os arquivos de licença principais do template e do RDS identificam licença MIT. Os arquivos principais de DICOM-Swift e TotalSegmentator identificam Apache 2.0. Licenças dos pesos, componentes de terceiros e condições de distribuição exigem auditoria separada.

## Ambiente

Na última verificação, o Mac apresentava macOS 27.2.1 em ARM64, IsiX DICOM Viewer 6.1.2 e ausência de ferramentas ativas do Xcode. A edição instalada do IsiX e a compatibilidade efetiva com o SDK ainda não foram comprovadas.

## Auditoria adicional em 5 de dezembro de 2026

- O Xcode foi instalado em `/Applications/Xcode.app`. `xcode-select -p` aponta para `/Applications/Xcode.app/Contents/Developer`, mas chamadas das ferramentas informam que a licença do Xcode ainda não foi aceita. Isso requer aceite local do usuário no Xcode ou por `sudo xcodebuild -license` no Terminal.
- `rustc` e `cargo` não estão instalados ou não estão no PATH.
- A CLI presente é `examples/seg_cli.rs`, apresentada pelo próprio arquivo como ferramenta de desenvolvimento/validação. Ela seleciona `total_fast` por padrão para CT, aceita `--device auto|gpu|cpu`, recebe um diretório DICOM e prefixo de saída, e grava máscara de rótulos u8 em `.bin` e metadados em `.json`.
- A saída declarada inclui dimensões, espaçamento, origem, modelo, tabela de classes e estruturas encontradas. A ordem declarada da máscara é `Volume::data`. A orientação completa e a transformada para as coordenadas DICOM precisam ser validadas no código e com dados de teste antes de exportar DICOM SEG.
- O código de dispositivo usa wgpu e seleciona Metal no macOS. Isso confirma suporte implementado no código, mas a GPU efetiva só será confirmada compilando e executando no Mac.
- O README do RDS declara que pesos são baixados sob demanda e ficam numa pasta local de modelos. A CLI lista modelos e informa tamanho pendente ou estado pronto. Não há pesos de modelo sendo redistribuídos nas cópias do repositório.
- O template IsiX lista as capacidades `viewer.read`, `database.read` e `database.import`; tarefas longas usam `context.startTask`. O template pede a menor capacidade necessária no manifesto do plugin. O teste de subprocesso, importação e carregamento no IsiX ainda depende de compilar e executar no host.
- Xcode 27.2 (build 27B52) and Swift 6.4.2 are now accessible after license acceptance. Git 2.54.0 is available.
- Rust stable 1.100.1 for `aarch64-apple-darwin` has been installed with rustup minimal profile.
- `git ls-remote` returned `f99236cc15ff6783cb4f8a703be6b63901306d80` as the RDS HEAD and `0d16687901b903f67b1bc10de12685587bb1606a` as the template HEAD on December 5, 2026. The previously downloaded template archive is pinned to that same commit. The RDS archive still needs its originating commit matched before treating it as reproducible.
