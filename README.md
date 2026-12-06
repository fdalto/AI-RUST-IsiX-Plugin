# TotalSegmentator para IsiX

Projeto de um plugin para o visualizador DICOM IsiX que integra o motor de segmentação do Rust DICOM Station. A proposta inicial é executar localmente o modelo TotalSegmentator para tomografias, gerar uma segmentação e importá-la no IsiX como DICOM SEG.

O processamento foi pensado para acontecer no próprio Mac, com os pesos do modelo armazenados localmente. O plugin ainda está em fase de auditoria e implementação. A execução, a geometria das máscaras, a compatibilidade com a versão instalada do IsiX e o uso da GPU precisam ser validados antes de qualquer uso clínico.

## Estado atual

- Fontes de referência em `Dependencies/upstream/` são cópias para auditoria e ficam fora do controle de versão.
- O Xcode, o Git e o Rust foram instalados no ambiente de desenvolvimento.
- Consulte `docs/UPSTREAM_AUDIT.md` para as evidências e pendências da auditoria.

## Referências principais

- [IsiXPluginTemplate](https://github.com/ThalesMMS/IsiXPluginTemplate)
- [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station)
- [DICOM-Swift](https://github.com/ThalesMMS/DICOM-Swift)
