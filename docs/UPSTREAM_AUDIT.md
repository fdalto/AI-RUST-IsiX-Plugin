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

## Implementação em 6 de dezembro de 2026

- A cópia local do RDS declara versão 0.12.13. Seu `Cargo.lock` tem SHA-256 `909e539bef67eaf539d30c2c1ac35fbd63c7029e36717731f674296b6ed0f754`. Os 583 arquivos fora de `data-test/` correspondem, por caminho e hash de blob Git, ao commit `f99236cc15ff6783cb4f8a703be6b63901306d80`. A árvore foi consultada na API pública do GitHub.
- A CLI original compilou em Release no Mac ARM64 e `seg_cli --list` confirmou `total_fast`, 117 classes, 3 mm, indicação Apache 2.0 e download de aproximadamente 135 MB.
- `rds-engines/src/autoseg/weights.rs` expõe `prepare_model` e define o peso inicial em `Dataset297_TotalSegmentator_total_3mm_1559subj.zip` na release upstream `v2.0.0-weights`. O provisionamento converteu os pesos para o cache local.
- `rds-domain/src/loader.rs` ordena os cortes pela projeção na normal, descarta duplicatas e usa o espaçamento mediano. O adaptador compara cada corte de origem com a grade efetivamente carregada. `rds-domain/src/dicomseg.rs` fornece o exportador base.
- DICOM-Swift contém `DicomSegmentationBuilder`, mas a versão inicial usa o exportador RDS para evitar um segundo pipeline de leitura e dependências adicionais no plugin.
- A interface ARM64 do SDK confirma `IsiXViewer.series()`, `IsiXDatabase.images(inSeries:)`, `IsiXPluginContext.startTask` e `IsiXDatabase.importFiles(at:)`. O bundle Release passou na verificação estática do template. O host instalado indica versão 6.1.2.

- O registro `autoseg::total::TOTAL` usa o identificador `total`, resolução de 1,5 mm e cinco submodelos versionados em `SPECS_15MM`. O catálogo declara licença Apache 2.0 e 117 estruturas, com aproximadamente 1,17 GB de arquivos de pesos antes da conversão.

## Discussões públicas de desempenho

- A [tabela do TotalSegmentator original](https://github.com/wasserth/TotalSegmentator/blob/master/resources/imgs/runtime_table.png) informa, em uma RTX 3090, 169 s e 8,5 GB de memória GPU para 1,5 mm contra 53 s e 7,4 GB para 3 mm em um volume de 512 × 512 × 458. O [README](https://github.com/wasserth/TotalSegmentator#resource-requirements) avisa que a v2 aumentou os tempos.
- Na [issue #185](https://github.com/wasserth/TotalSegmentator/issues/185), um colaborador comparou os dois modos da v2 no Slicer e obteve 118/40 s no tórax e 139/53 s no fígado (1,5/3 mm). O mantenedor relata maior ganho de `roi_subset` em alta resolução. A [issue #250](https://github.com/wasserth/TotalSegmentator/issues/250) relata lentidão no M3 Max em 2023, com backend efetivo sem confirmação.
- O [RDS documenta](https://github.com/alexprotom/rust-dicom-station/blob/main/docs/auto-segmentation.md#run-times) 145 s para 1,5 mm e 5,5 s para 3 mm na RTX 4070/Vulkan, com 240 contra 8 janelas e kernels já autotunados. As convoluções dominam a execução. A proporção de 26,4× é próxima dos 25,4× medidos no M4, em outra amostra. O RDS também documenta a seleção de submodelos e a perda de concordância ao remover a sobreposição.

## Catálogo completo do RDS

Inventário reproduzido com `seg_cli --list` no RDS 0.12.13 fixado neste projeto. São 81 entradas automáticas, incluindo variantes de resolução e folds. Os tamanhos são estimativas de download com cache vazio. Variantes podem compartilhar pesos. Para VISTA-3D, a tabela informa as classes solicitadas por variante, dentro de um mapa de 132 rótulos. O plugin 1.6 expõe 30 entradas de TC em cinco categorias e inclui todos os 16 IDs de TC da seleção prioritária. Veja as categorias e a instalação em [INSTALL.md](INSTALL.md).

| ID | Modalidade | Classes | Licença dos pesos | Download | Tarefa no RDS |
| --- | --- | ---: | --- | ---: | --- |
| `total_fast` | CT | 117 | Apache-2.0 | 135 MB | total, 3 mm |
| `total` | CT | 117 | Apache-2.0 | 1.17 GB | total, 1.5 mm |
| `total_fastest` | CT | 117 | Apache-2.0 | 135 MB | total, 6 mm |
| `total_v3_fast` | CT | 117 | Apache-2.0 | 242 MB | total v3, 3 mm |
| `total_v3` | CT | 117 | Apache-2.0 | 1.77 GB | total v3, 1.5 mm |
| `total_v3_fastest` | CT | 117 | Apache-2.0 | 132 MB | total v3, 6 mm |
| `total_v3_small_fast` | CT | 117 | Apache-2.0 | 242 MB | total v3 small, 3 mm |
| `total_v3_small` | CT | 117 | Apache-2.0 | 1.77 GB | total v3 small, 1.5 mm |
| `total_mr_fast` | MR | 50 | Apache-2.0 | 126 MB | total MR, 3 mm |
| `total_mr` | MR | 50 | Apache-2.0 | 464 MB | total MR, 1.5 mm |
| `total_mr_fastest` | MR | 50 | Apache-2.0 | 44.7 MB | total MR, 6 mm |
| `mrsegmentator` | CT, MR | 40 | Apache-2.0 | 1.15 GB | MRSegmentator |
| `mrsegmentator_fold0` | CT, MR | 40 | Apache-2.0 | 1.15 GB | MRSegmentator, one fold |
| `body_fast` | CT | 2 | Apache-2.0 | 124 MB | body, 6 mm |
| `body` | CT | 2 | Apache-2.0 | 233 MB | body, 1.5 mm |
| `body_mr_fast` | MR | 2 | Apache-2.0 | 42.7 MB | body MR, 6 mm |
| `body_mr` | MR | 2 | Apache-2.0 | 230 MB | body MR, 1.5 mm |
| `lung_vessels` | CT | 4 | Apache-2.0 | 365 MB | Lung airways and vessels |
| `lung_nodules` | CT | 2 | Apache-2.0 | 900 MB | Lung nodules |
| `pleural_pericard_effusion` | CT | 3 | Apache-2.0 | 369 MB | Pleural and pericardial effusion |
| `trunk_cavities` | CT | 4 | Apache-2.0 | 233 MB | Trunk cavities |
| `breasts` | CT | 1 | Apache-2.0 | 234 MB | Breasts |
| `liver_vessels` | CT | 2 | Apache-2.0 | 365 MB | Liver vessels |
| `liver_segments` | CT | 8 | Apache-2.0 | 365 MB | Liver segments (Couinaud) |
| `liver_lesions` | CT | 1 | Apache-2.0 | 366 MB | Liver lesions |
| `kidney_cysts` | CT | 2 | Apache-2.0 | 365 MB | Kidney cysts |
| `abdominal_muscles` | CT | 22 | Apache-2.0 | 249 MB | Abdominal muscles |
| `head_glands_cavities` | CT | 19 | Apache-2.0 | 366 MB | Head glands and cavities |
| `headneck_bones_vessels` | CT | 12 | Apache-2.0 | 366 MB | Head and neck bones and vessels |
| `head_muscles` | CT | 11 | Apache-2.0 | 365 MB | Head muscles |
| `headneck_muscles` | CT | 23 | Apache-2.0 | 595 MB | Head and neck muscles |
| `oculomotor_muscles` | CT | 19 | Apache-2.0 | 365 MB | Oculomotor muscles |
| `craniofacial_structures` | CT | 7 | Apache-2.0 | 365 MB | Craniofacial structures |
| `teeth` | CT | 77 | Apache-2.0 | 597 MB | Teeth (FDI) and jaw |
| `cerebral_bleed` | CT | 1 | Apache-2.0 | 460 MB | Intracerebral haemorrhage |
| `ventricle_parts` | CT | 12 | Apache-2.0 | 368 MB | Brain ventricle parts |
| `hip_implant` | CT | 1 | Apache-2.0 | 368 MB | Hip implant |
| `vertebrae_body` | CT | 2 | Apache-2.0 | 234 MB | Vertebral bodies and discs |
| `vertebrae_pp` | CT | 24 | Apache-2.0 | 234 MB | Vertebral bodies, numbered |
| `vertebrae_mr` | MR | 25 | Apache-2.0 | 231 MB | Vertebrae and discs (MR) |
| `liver_segments_mr` | MR | 8 | Apache-2.0 | 356 MB | Liver segments (MR) |
| `liver_lesions_mr` | MR | 1 | Apache-2.0 | 358 MB | Liver lesions (MR) |
| `brain_aneurysm` | MR | 1 | CC BY-NC 4.0 | 1.17 GB | Brain aneurysm (TOF MRA) |
| `heartchambers_highres` | CT | 7 | TotalSegmentator licence | 370 MB | Heart chambers, 1.5 mm |
| `coronary_arteries` | CT | 1 | TotalSegmentator licence | 370 MB | Coronary arteries |
| `aortic_sinuses` | CT | 4 | TotalSegmentator licence | 370 MB | Aortic sinuses |
| `aorta_annulus` | CT | 2 | TotalSegmentator licence | 1.18 GB | Aortic annulus |
| `aortic_dissection` | CT | 2 | TotalSegmentator licence | 1.18 GB | Aortic dissection |
| `pulmonary_artery_landmarks` | CT | 7 | TotalSegmentator licence | 1.18 GB | Pulmonary artery landmarks |
| `renal_arteries` | CT | 3 | TotalSegmentator licence | 235 MB | Renal arteries |
| `tissue_types` | CT | 3 | TotalSegmentator licence | 235 MB | Tissue types |
| `tissue_4_types` | CT | 4 | TotalSegmentator licence | 235 MB | Tissue types, four |
| `appendicular_bones` | CT | 11 | TotalSegmentator licence | 235 MB | Appendicular bones |
| `thigh_shoulder_muscles` | CT | 18 | TotalSegmentator licence | 235 MB | Thigh and shoulder muscles |
| `face` | CT | 1 | TotalSegmentator licence | 235 MB | Face |
| `brain_structures` | CT | 16 | TotalSegmentator licence | 370 MB | Brain structures |
| `tissue_types_mr` | MR | 3 | TotalSegmentator licence | 235 MB | Tissue types (MR) |
| `appendicular_bones_mr` | MR | 8 | TotalSegmentator licence | 235 MB | Appendicular bones (MR) |
| `thigh_shoulder_muscles_mr` | MR | 18 | TotalSegmentator licence | 235 MB | Thigh and shoulder muscles (MR) |
| `face_mr` | MR | 1 | TotalSegmentator licence | 235 MB | Face (MR) |
| `msd_liver` | CT | 2 | CC BY-NC 4.0 | 250 MB | MSD liver and liver tumour |
| `msd_lung` | CT | 1 | CC BY-NC 4.0 | 250 MB | MSD lung tumour |
| `msd_pancreas` | CT | 2 | CC BY-NC 4.0 | 250 MB | MSD pancreas and pancreatic tumour |
| `msd_hepatic_vessel` | CT | 2 | CC BY-NC 4.0 | 250 MB | MSD hepatic vessels and liver tumour |
| `msd_spleen` | CT | 1 | CC BY-NC 4.0 | 250 MB | MSD spleen |
| `msd_colon` | CT | 1 | CC BY-NC 4.0 | 250 MB | MSD colon cancer |
| `btcv_abdomen` | CT | 13 | CC BY-NC 4.0 | 250 MB | BTCV abdominal organs |
| `kits19` | CT | 2 | CC BY-NC 4.0 | 250 MB | KiTS19 kidney and kidney tumour |
| `segthor` | CT | 4 | CC BY-NC 4.0 | 250 MB | SegTHOR thoracic organs at risk |
| `lungmask_r231` | CT | 2 | Apache-2.0 | 124 MB | lungmask R231 |
| `lungmask_lobes` | CT | 5 | Apache-2.0 | 124 MB | lungmask LTRCLobes |
| `lungmask_lobes_r231` | CT | 5 | Apache-2.0 | 249 MB | lungmask LTRCLobes + R231 |
| `lungmask_r231covid` | CT | 2 | Apache-2.0 | 124 MB | lungmask R231CovidWeb |
| `monai_wholebody` | CT | 104 | Apache-2.0 | 75.2 MB | MONAI whole body, 1.5 mm |
| `monai_wholebody_lowres` | CT | 104 | Apache-2.0 | 75.2 MB | MONAI whole body, 3 mm |
| `ctfm_wholebody` | CT | 117 | Apache-2.0 | 349 MB | CT-FM whole body |
| `vista3d` | CT | 117 | NVIDIA Open Model License | 872 MB | VISTA-3D |
| `vista3d_lesions` | CT | 7 | NVIDIA Open Model License | 872 MB | VISTA-3D lesions |
| `nv_ctmr_ct` | CT | 117 | NVIDIA non-commercial | 872 MB | NV-Segment-CTMR, CT |
| `nv_ctmr_mr` | MR | 50 | NVIDIA non-commercial | 872 MB | NV-Segment-CTMR, MR body |
| `nv_ctmr_brain` | MR | 132 | NVIDIA non-commercial | 872 MB | NV-Segment-CTMR, MR brain |

### Funções com outras entradas

- `custom_<nome>` registra pesos próprios nnU-Net v2 compatíveis. As classes, a modalidade e a licença dependem do pacote.
- MedSAM2 oferece `latest`, `ct-lesion`, `mri-liver`, `flare25-recist`, `2411`, `eff-tiny` e `eff-small` para propagação a partir de caixa ou pontos. A documentação relata milissegundos para refino de uma fatia já codificada na GPU. O tempo de propagação depende do intervalo. Os termos publicados dos pesos restringem o uso a pesquisa e educação.
- VISTA-3D em modo de pontos e nnInteractive refinam máscaras com interação na imagem. O RDS relata segundos por interação em GPU e um minuto ou mais em CPU. Os pesos de nnInteractive são CC BY-NC-SA 4.0.
- SegVol segmenta com pontos, caixa ou texto. O RDS relata cerca de 6 s por janela em CPU desktop. A documentação dos pesos não declara uma licença.
- TotalSynth gera TC sintética a partir de RM ou CBCT, com `sct_mr`, `sct_cbct`, `sct_mr_cbct`, `sct_mr_dixon` e checkpoints customizados. Os pesos publicados são CC BY-NC 4.0. O RDS cita 24 s para um checkpoint e 82 s para cinco em GPU de 24 GB no projeto de origem. O caminho wgpu do RDS não tem tempo publicado.

### Tempos de referência

O benchmark automático do RDS usa a TC pública de 133 cortes, kernels já autotunados, i9-14900K e RTX 4070 via Vulkan. Na versão 0.12.12, o Total v2 de 3 mm levou 8,6 s em CPU e 5,5 s em GPU, o v3 de 3 mm levou 12,0 s e 5,5 s, e o v2 de 1,5 mm completo levou 298 s e 145 s. O RDS não publica tempo individual para a maioria das outras tarefas. A tabela de concordância com a implementação de referência não é um benchmark de tempo. Nos testes locais em Metal, essa TC levou cerca de 20 s com v2 de 3 mm. A hipótese para v3 de 3 mm é a mesma ordem de grandeza na mesma TC, a confirmar no M4.

O Lungmask de lobos tem um ensaio separado de 7,4 min em CPU com dois núcleos limitados na TC de 133 cortes. Os resultados de SegVol, MedSAM2 e VISTA em modo de pontos medem janela ou interação. Tempos de aplicações e hardwares diferentes não devem ser convertidos em previsão de exame completo.

Fontes: [catálogo e benchmarks automáticos](https://github.com/alexprotom/rust-dicom-station/blob/main/docs/auto-segmentation.md), [modos interativos](https://github.com/alexprotom/rust-dicom-station/blob/main/docs/interactive-segmentation.md), [MedSAM2](https://github.com/alexprotom/rust-dicom-station/blob/main/docs/medsam2.md), [SegVol](https://github.com/alexprotom/rust-dicom-station/blob/main/docs/segvol.md) e [TotalSynth](https://github.com/alexprotom/rust-dicom-station/blob/main/docs/synthetic-ct.md).
