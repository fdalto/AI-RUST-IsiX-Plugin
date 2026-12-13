# Roteiro

## Etapa 1 — plugin local

1. Auditar os upstreams, preparar builds ARM64 e provisionar o TotalSegmentator CT Fast.
2. Integrar menu, série ativa, execução assíncrona, cancelamento e seleção explícita de backend.
3. Validar a grade de origem, exportar e guardar o DICOM SEG com referências por corte, e disponibilizar uma série colorida opcional para revisão.
4. Testar a 1.8.1 no IsiX. Confirmar a importação do SEG, a abertura e o atalho da revisão, o sufixo de TotalSegmentator e MONAI e o alinhamento em axial, coronal e sagital.
5. Exercitar **Ajustar GPU** com pesos disponíveis, cancelamento, troca de exame e recuperação de temporários. Validar instalação limpa e registrar tempos e memória em execução offline.
6. Exercitar o catálogo CT no painel por região e conferir o DICOM SEG e a revisão de cada família com séries anonimizadas adequadas.

Acompanhe os resultados em [STATUS.md](STATUS.md) e os critérios completos na [especificação da V1](docs/AI-RUST-IsiX-Plugin.md).

## Etapas futuras

- **Etapa 2:** alternar overlays já importados, conforme as APIs de hotkey e visualização do IsiX.
- **Etapa 3:** medir desempenho no hardware de referência e avaliar os modelos de lesões existentes e licenciados.
- **Etapa 4:** avaliar mensurações, topografia e texto estruturado com confirmação do radiologista.
