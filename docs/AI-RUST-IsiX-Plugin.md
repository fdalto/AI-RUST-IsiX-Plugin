# AI-RUST-IsiX-Plugin

- **Documento de especificação e roteiro de implementação — V1**
- **Plataforma inicial:** macOS Apple Silicon (ARM64)
- **Equipamento de referência:** MacBook Air M4, 24 GB de memória unificada
- **Arquitetura:** plugin Swift para IsiX + motor de inferência Rust em executável separado

## 1. Visão do projeto

Desenvolver um plugin nativo para o visualizador DICOM IsiX que execute modelos de segmentação médica localmente, aproveitando as implementações existentes no Rust DICOM Station (RDS), com aceleração pela GPU Apple via backend compatível com Metal.

A primeira versão deve funcionar sem servidor de inferência, Docker ou Python em tempo de execução. O usuário instala o plugin e, se necessário, um pacote complementar com o executável Rust, os pesos dos modelos e a estrutura de armazenamento local. Depois do provisionamento, a segmentação deve funcionar offline.

O objetivo futuro é um assistente de radiologia quantitativa: enquanto o radiologista interpreta o exame normalmente, o motor pode segmentar anatomia e potenciais lesões em segundo plano. Em momento oportuno, o médico ativa as máscaras e confere as medidas. Em uma fase posterior, o plugin poderá oferecer texto com dimensões, volume, densidade e topografia para copiar ao sistema de laudos.

**Escopo imediato:** construir a infraestrutura funcional do plugin, utilizando os modelos e o motor existentes. Não desenvolver novos detectores, treinar redes neurais, criar um motor de diagnóstico ou gerar frases patológicas na primeira versão.

## 2. Repositórios de referência

| Repositório | Uso previsto |
| --- | --- |
| [IsiXPluginTemplate](https://github.com/ThalesMMS/IsiXPluginTemplate) | Template Xcode, SDK IsiXPluginKit e contrato de integração do plugin. |
| [Rust DICOM Station](https://github.com/alexprotom/rust-dicom-station) | Motor Rust, catálogo de modelos, pré-processamento, inferência, pós-processamento e interface CLI. |
| [DICOM-Swift](https://github.com/ThalesMMS/DICOM-Swift) | Biblioteca candidata para construir DICOM SEG e preservar referências DICOM. |
| [IsiX-DICOM-Viewer-macOS](https://github.com/ThalesMMS/IsiX-DICOM-Viewer-macOS) | Referência de distribuição e comportamento do visualizador, conforme conteúdo acessível. |
| [TotalSegmentator original](https://github.com/wasserth/TotalSegmentator) | Referência de modelos, licenças, rótulos e validação de resultados. |
| [TotalSegmentator-OsiriX-Horos-Plugin](https://github.com/ThalesMMS/TotalSegmentator-OsiriX-Horos-Plugin) | Referência opcional de interface e fluxo de segmentação. |
| [TotalSegmentator-MLX](https://github.com/ThalesMMS/TotalSegmentator-MLX) | Alternativa futura para benchmark de backend Apple; não é dependência da V1 Rust. |
| [TotalSegmentator-Swift](https://github.com/ThalesMMS/TotalSegmentator-Swift) | Alternativa futura; acesso e implementação completa ainda não confirmados. |

O Codex deve verificar os repositórios, a documentação, as versões e as licenças antes de implementar. Não assumir que nomes de APIs, caminhos de build, flags ou exemplos citados em conversas anteriores continuam válidos. Fixar commits/tags testados. Não modificar o IsiX original nem os repositórios upstream diretamente; usar dependências fixadas e, se indispensável, um fork ou patch documentado.

## 3. Arquitetura da V1 — executável separado

```mermaid
flowchart TD
    A[IsiX: série DICOM selecionada] --> B[Plugin Swift / IsiXPluginKit]
    B --> C[Gerenciador de tarefas e modelos locais]
    C --> D[Executável Rust ARM64 / subprocesso]
    E[Pesos locais previamente instalados] --> D
    D --> F[Pré-processamento + inferência GPU + pós-processamento]
    F --> G[Máscara volumétrica + metadados geométricos e de classes]
    G --> H[Conversor para DICOM SEG]
    H --> I[Importação no IsiX]
    I --> J[Overlay sob demanda - etapa 2]
    G -. futuro .-> K[Motor quantitativo - etapa 4]
```

- O plugin Swift gerencia a interface, a seleção da série, as permissões, as tarefas assíncronas e a importação do resultado.
- O executável Rust reutiliza o motor existente no RDS. Não reimplementar o nnU-Net nem converter os modelos MLX para Rust se o RDS já suporta os pesos necessários.
- Usar a interface CLI existente, se ela satisfizer os requisitos. Se necessário, criar um wrapper CLI pequeno, mantendo o núcleo de inferência intacto.
- Executar o binário ARM64 diretamente em produção; não usar `cargo run`, compilação em tempo de uso ou shell para interpolar parâmetros do exame.
- Preferir GPU compatível com Metal; oferecer CPU como alternativa explícita. Informar o backend efetivamente usado e evitar fallback silencioso.
- O motor recebe caminhos dos arquivos DICOM ou um manifesto da série, parâmetros do modelo e diretório de saída. O plugin recebe a máscara e os metadados necessários à reconstrução espacial.
- A V1 pode iniciar um processo por tarefa. Processo persistente, cache de modelos carregados na memória e integração FFI ficam condicionados a benchmarks posteriores. Não migrar para V2 antes de medir os gargalos.

## 4. Roteiro por etapas

### Etapa 1 — Implementação do ecossistema Rust + IsiX (escopo atual)

**Objetivo:** chegar a um plugin funcional, com a interface de seleção de modelos, execução local e entrega da segmentação ao IsiX. Começar por um único modelo, preferencialmente TotalSegmentator CT Fast (3 mm), se confirmado no RDS.

#### 1.1. Auditoria e prova de funcionamento do motor

- Inspecionar o workspace Cargo do RDS e localizar a CLI de segmentação (anteriormente referida como `seg_cli`). Conferir `--help`, dependências, formato de entrada/saída, tipos dos rótulos, geometria e flags de CPU/GPU.
- Compilar o motor em modo release para macOS ARM64, verificando o backend e a compatibilidade real com Metal no Mac M4.
- Baixar os pesos de um modelo inicial pelos meios autorizados do upstream, provisioná-los localmente e executar a segmentação de uma TC anonimizada.
- Registrar comando de build reproduzível, versão do motor, modelo, logs, formato de saída, tempo e consumo de memória. Se a CLI não fornecer geometria suficiente, estender a saída do wrapper antes de integrar.
- Verificar que uma segunda inferência funciona sem rede, sem Python e sem baixar pesos novamente.

#### 1.2. Estrutura básica do plugin

- Partir do template oficial do IsiXPluginKit e utilizar a edição do IsiX compatível com plugins, conforme documentação da versão instalada.
- Criar entrada de menu para abrir a interface do TotalSegmentator.
- Obter a série ativa e validar modalidade, instâncias, dimensões e geometria. Não combinar séries, fases ou orientações diferentes inadvertidamente.
- Solicitar apenas as permissões exigidas pela versão do SDK.
- Executar a tarefa em segundo plano sem bloquear a navegação do visualizador.

#### 1.3. Bridge Swift → Rust

- Criar `RustEngineRunner` usando `Foundation.Process`, ou mecanismo suportado pelo host se houver restrições.
- Passar argumentos como array, capturar stdout/stderr sem deadlock, distinguir erros e saídas bem-sucedidas, suportar cancelamento e impedir tarefas concorrentes que esgotem a memória.
- Usar diretório exclusivo por tarefa; associar cada resultado ao Study/Series UID original, mesmo que o usuário troque de exame durante a inferência.
- Definir contrato de saída versionado: máscara de rótulos, dimensões, tipo de dado, ordem dos voxels, transformada espacial, orientação, catálogo de classes, modelo/versão e status. Usar o formato upstream quando for suficiente; adaptar apenas o necessário.

#### 1.4. Conversão para DICOM SEG e importação

- Implementar `LabelMapReader` e `DICOMSEGExporter`, preferindo a biblioteca DICOM-Swift se sua API atender ao caso.
- Garantir correspondência exata da máscara com a série original. Tratar orientação, lateralidade, espaçamento, posição dos cortes, ordem das instâncias e transformações do pré/pós-processamento. Não simplesmente redimensionar arrays ignorando as coordenadas físicas.
- Preservar Frame of Reference UID, referências às SOP Instance UIDs, geometria e metadados dos segmentos; gerar novos UIDs para o objeto derivado.
- Criar objeto DICOM SEG válido e importar pelo SDK do IsiX. Testar a reabertura e a correspondência visual em axial, coronal e sagital, quando suportado.
- Nesta etapa basta comprovar a importação e a visualização pelo mecanismo nativo. O atalho e o controle dedicado de overlays pertencem à etapa 2.

#### 1.5. Interface inicial (alvo da V1)

```text
AI-RUST-IsiX-Plugin
Motor: Rust | Apple Silicon

Série ativa: [descrição / modalidade]
Modelo:      [Total — CT ▼]
Resolução:   [Fast 3 mm ▼]
Backend:     [GPU] [CPU] [Auto, se suportado]
Pesos:       Instalado localmente / Não instalado

[x] Gerar DICOM SEG
[x] Importar no IsiX (se suportado)
[ ] Enviar ao PACS (opcional, não obrigatório para V1)

[Executar segmentação]  [Cancelar]
Status: preparação / inferência / pós-processamento / importação
Tempo: ... | Backend efetivo: ...
```

O catálogo exibido deve ser gerado a partir dos modelos realmente suportados pelo motor. Não oferecer resoluções inexistentes para uma tarefa. Depois de validar o modelo inicial, expor progressivamente os demais modelos prontos e licenciados do RDS (por exemplo, TC total, RM total, vértebras, cistos renais, lesões hepáticas ou hemorragia cerebral, conforme disponibilidade confirmada). Nenhum algoritmo adicional de detecção é necessário nesta fase.

Se o progresso percentual real não estiver disponível, exibir estágio e tempo decorrido, sem inventar porcentagens. Mostrar erros claros para modelo ausente, série incompatível, falha do motor, memória insuficiente e importação malsucedida.

#### 1.6. Empacotamento e testes

- Gerar plugin instalável e executável Rust release, com assinatura e requisitos de carregamento conforme o IsiX/macOS. A instalação deve documentar versões compatíveis.
- Implementar instalador/provisionador complementar para pesos e recursos, se necessário, com verificação de integridade e espaço livre.
- Testar instalação limpa, execução offline, cancelamento, troca de exame, falhas e limpeza dos temporários.
- Documentar o procedimento de uso e diagnóstico de falhas. Não apresentar a V1 como validada para uso diagnóstico autônomo.

### Etapa 2 — Overlays controlados por hotkey

Após a V1 funcionar, criar uma experiência de análise sem interferência visual: as segmentações podem ser calculadas em segundo plano, mas permanecem ocultas até solicitação do radiologista.

- Implementar atalho configurável (sugestão: `Option+A`) para mostrar/ocultar as máscaras, sem reinferência e sem modificar as imagens originais.
- Permitir ativação por estrutura ou conjunto de segmentos e controle de opacidade, conforme recursos do SDK.
- Verificar se o SDK permite controlar overlays de DICOM SEG e registrar hotkeys. Se não permitir, avaliar ROIs nativas do tipo máscara ou solicitar ao desenvolvedor do IsiX a API mínima necessária. Não usar automação frágil da interface como solução definitiva.
- Preservar a associação ao exame correto e permitir revisar resultados previamente importados.

**Critério de sucesso:** o radiologista navega normalmente, ativa/desativa as máscaras rapidamente e não precisa esperar uma nova inferência para alternar sua visualização.

### Etapa 3 — Desempenho e avaliação dos modelos de lesões existentes

- Medir desempenho no M4/24 GB e testar impacto sobre a fluidez do IsiX.
- Avaliar os modelos automáticos de patologias já incorporados ao RDS, sem treinar novos modelos. Priorizar cistos renais, lesões hepáticas, nódulos pulmonares, derrames e hemorragia cerebral, quando confirmados no catálogo e permitidos pelas respectivas licenças.
- Comparar as máscaras com a implementação original e com revisão do radiologista. Avaliar concordância geométrica, sensibilidade por lesão, falsos positivos e limitações por protocolo/resolução.
- Para estruturas pequenas, testar o modelo na resolução adequada. Não considerar uma máscara de 3–6 mm suficiente para mensurar lesões milimétricas.
- Decidir quais workflows serão habilitados por padrão e se vale a pena manter um processo Rust persistente para reduzir a latência de inicialização/carregamento dos modelos.

**Não faz parte desta etapa:** construir um detector genérico de patologias ou incluir cálculos renais, calcificações e outras classes sem um modelo automático apropriado confirmado.

### Etapa 4 — Mensurações, topografia e texto (opcional / futura)

Somente depois da estabilidade da plataforma e da avaliação dos modelos, criar um motor quantitativo independente que receba as máscaras e as imagens originais.

- Separar lesões individuais quando aplicável; calcular maior diâmetro axial, eixo perpendicular, dimensões nos planos anatômicos, maior diâmetro tridimensional e volume.
- Calcular atenuação em UH a partir da TC original e topografia por relação com as máscaras anatômicas (órgão, lado, lobo ou segmento), quando válidas.
- Apresentar ROIs editáveis e navegação ao achado, permitindo correção, rejeição e confirmação pelo radiologista.
- Gerar JSON estruturado e, opcionalmente, DICOM SR TID 1500, além do DICOM SEG.
- Gerar frases por templates determinísticos, com valores preservados e classificação clínica conferida pelo médico. Oferecer cópia para clipboard por hotkey. LLM e interpretação diagnóstica automática não são requisitos.
- Avaliar separadamente modelos interativos, como MedSAM2 ou nnInteractive, para lesões não contempladas pelos modelos automáticos.

A ausência de segmentação não significa ausência de doença. Medidas devem ser verificadas pelo radiologista e obedecer ao método adequado para cada achado.

## 5. Instalação local e armazenamento

Proposta inicial, sujeita às restrições de sandbox/permissões do IsiX:

```text
~/Library/Application Support/TotalSegmentator-IsiX/
├── engine/              # Executável Rust ARM64, se não estiver no bundle
├── models/              # Pesos persistentes, organizados por ID e versão
├── manifests/           # Catálogo, origem, licença, checksum e compatibilidade
├── config/              # Preferências do plugin
└── logs/                # Logs técnicos sem dados identificáveis do paciente

~/Library/Caches/TotalSegmentator-IsiX/
└── jobs/<UUID>/         # Entradas/saídas temporárias de cada inferência
```

O instalador pode ser dividido em dois componentes: plugin e pacote do motor/modelos. O plugin detecta a instalação complementar, verifica a versão e informa quais modelos estão disponíveis. O executável pode alternativamente ser empacotado no bundle, conforme o SDK e a assinatura.

- Instalar pesos selecionados previamente; permitir instalação de modelos adicionais sob demanda, fora do fluxo de inferência. Usar um manifesto com tamanho, hash, versão, licença e backend compatível.
- Evitar duplicação de pesos e conversões repetidas. Se o motor exigir conversão inicial, fazê-la uma única vez durante o provisionamento.
- Não exigir internet durante a inferência. Não enviar exames, máscaras ou dados de pacientes para serviços externos.
- Reutilizar os arquivos DICOM originais em modo somente leitura quando possível; se for necessário copiar, usar a área temporária protegida.
- Limpar arquivos de pacientes ao finalizar/cancelar a tarefa e prever recuperação de resíduos após falha. Não apagar o resultado já importado nem o cache persistente de pesos.
- Documentar espaço em disco conforme os modelos efetivamente instalados. Não presumir que todos os modelos tenham o mesmo consumo.
- Verificar licença do código, pesos e dependências antes de distribuir ou empregar profissionalmente cada modelo. Modelos restritos não devem ser habilitados para uso clínico/comercial sem autorização.

## 6. Estratégia de desempenho

A velocidade é um requisito desde a primeira etapa, mas sem comprometer a geometria ou a fidelidade das máscaras.

| Decisão inicial | Motivo |
| --- | --- |
| Rust compilado em release, ARM64 | Evitar overhead de debug e emulação x86. |
| GPU Metal quando suportada | Aproveitar a GPU Apple Silicon; confirmar backend efetivo. |
| Pesos locais e persistentes | Eliminar download e conversão repetidos. |
| Inferência assíncrona | Manter o IsiX disponível durante o processamento. |
| Uma tarefa pesada por vez inicialmente | Reduzir pressão sobre a memória unificada e evitar instabilidade. |
| Evitar cópias, I/O e conversões desnecessárias | Reduzir latência de ponta a ponta. |
| Otimizar somente após profiling | Identificar se o gargalo é carregamento, GPU, resampling, I/O ou DICOM SEG. |

Registrar separadamente inicialização/carregamento, leitura DICOM, pré-processamento, inferência, pós-processamento, geração SEG e importação. Medir tempo total, pico de memória, backend, modelo/resolução e características da série. Repetir com o mesmo exame em execução fria e subsequentes; reportar mediana e variabilidade.

**Meta de produto:** terminar a segmentação enquanto o radiologista ainda analisa o exame, idealmente em poucos segundos para modelos rápidos quando possível. Não assumir uma meta garantida de 10 segundos: ela depende do modelo, volume, backend, aquecimento e hardware. Definir metas numéricas realistas após o primeiro benchmark no M4. Avaliar o processo persistente somente se a inicialização e o carregamento forem gargalos relevantes.

## 7. Organização sugerida do repositório

```text
AI-RUST-IsiX-Plugin/
├── README.md
├── docs/AI-RUST-IsiX-Plugin.md
├── Plugin/                    # Projeto Xcode e código Swift do plugin
│   ├── TotalSegmentatorPlugin.swift
│   ├── SegmentationWindow.swift
│   ├── SegmentationTask.swift
│   └── ModelManager.swift
├── Bridge/
│   ├── RustEngineRunner.swift
│   ├── LabelMapReader.swift
│   └── DICOMSEGExporter.swift
├── Engine/                    # Wrapper Rust e dependência RDS fixada
├── Dependencies/              # Referências/pins das dependências upstream
├── Resources/
│   ├── Models.json
│   └── EngineContract.json
├── Tests/
│   ├── Geometry/
│   ├── Integration/
│   └── Fixtures/              # Apenas dados sintéticos ou anonimizados
├── Scripts/
│   ├── build-engine.sh
│   ├── build-plugin.sh
│   ├── provision-models.sh
│   └── install-plugin.sh
└── docs/
    ├── IMPLEMENTATION_STATUS.md
    ├── UPSTREAM_AUDIT.md
    ├── INSTALL.md
    └── BENCHMARKS.md
```

Adaptar essa estrutura ao template oficial. Não versionar executáveis grandes, pesos de modelos, exames de pacientes ou temporários no Git. Utilizar `.gitignore` e um mecanismo explícito de provisionamento.

## 8. Critérios de aceitação da primeira etapa

- [ ] Plugin carregado pelo IsiX compatível, com menu e janela de configuração funcionais.
- [ ] Motor Rust release ARM64 executado com pelo menos um modelo real do RDS.
- [ ] Backend GPU confirmado no M4, quando suportado; CPU disponível como alternativa documentada.
- [ ] Pesos provisionados localmente e segunda execução offline, sem download adicional nem Python/Docker.
- [ ] Segmentação assíncrona de uma série DICOM anonimizada, sem bloquear o visualizador.
- [ ] Resultado real do motor convertido em DICOM SEG válido e referenciado corretamente à série original.
- [ ] Importação e verificação da máscara no IsiX, inclusive orientação e lateralidade.
- [ ] Interface permite selecionar as opções efetivamente suportadas, apresenta status e permite cancelar.
- [ ] Erros e falta de modelos são tratados sem travar o IsiX; temporários são gerenciados com segurança.
- [ ] Tempos básicos e memória registrados para estabelecer a linha de base da etapa 3.
- [ ] Instalação e build reproduzíveis, versões/licenças registradas e limitações documentadas.

**Marco da V1:** completar o ciclo série DICOM → inferência Rust local → DICOM SEG → importação no IsiX. Não exigir hotkeys, classificação de patologias, mensuração automática, geração de laudos ou envio PACS para declarar a primeira etapa funcional.

---

## 9. Instruções iniciais para o Codex

Use este documento como especificação do projeto. Trabalhe na **Etapa 1 apenas**, de maneira incremental. A finalidade não é reescrever o TotalSegmentator, mas integrar um motor existente a um plugin funcional de macOS.

### Ordem de execução

1. **Auditar antes de escrever código:** clonar/inspecionar os repositórios necessários, verificar os commits e as licenças, ler o template do IsiX e localizar a interface CLI do RDS. Produzir `docs/UPSTREAM_AUDIT.md` com evidências (arquivos, símbolos, versões, comandos confirmados), incluindo limitações. Verificar se o ambiente oferece macOS ARM64, Xcode, Rust e uma instalação compatível do IsiX. Não simular validação em macOS se o ambiente for Linux ou remoto.
2. **Provar o motor:** preparar script de build release e provisionamento do modelo inicial. Executar, quando houver ambiente e exame anonimizado disponíveis, a CLI com GPU e pesos locais. Validar a saída e documentar o contrato real; testar também offline.
3. **Provar o plugin:** criar um plugin mínimo baseado no template, carregar no IsiX e acessar a série ativa. Confirmar APIs e permissões para subprocesso, tarefas, leitura e importação. Se o SDK impedir alguma ação, registrar o bloqueio e propor a adaptação mínima.
4. **Integrar:** implementar `RustEngineRunner`, `ModelManager`, gerenciamento de tarefas, cancelamento, logs, parser da saída e interface inicial. Usar argumentos e IDs do catálogo verificado, não valores presumidos.
5. **Entregar o resultado:** implementar conversão DICOM SEG e importação, com testes de geometria e identificação de segmentos. Testar alinhamento e lateralidade com casos sintéticos e exame anonimizado. Não retornar máscaras desalinhadas como sucesso.
6. **Empacotar:** preparar instalação reproduzível do plugin e, se necessário, do pacote complementar de motor/pesos, incluindo verificação de integridade e funcionamento offline.
7. **Verificar e documentar:** registrar comandos efetivamente executados, resultados, testes aprovados/reprovados, tempos medidos e itens pendentes em `docs/IMPLEMENTATION_STATUS.md`. Entregar código e instruções de instalação/teste para o M4. Manter commits pequenos e rastreáveis.

### Restrições obrigatórias

- Não treinar redes, não criar modelos novos e não implementar a fase de patologias, mensurações ou texto agora.
- Não adicionar dependência de Python, Docker ou serviços de inferência externos ao runtime do plugin.
- Não substituir o motor RDS por outro backend sem justificar um bloqueio comprovado.
- Não inventar APIs do SDK, argumentos da CLI, suporte a modelos, tempos ou resultados de testes. Se algo não for verificável, marcar como pendente e fornecer o teste necessário.
- Não usar exames identificáveis para testes, não enviar dados clínicos a terceiros e não registrar dados sensíveis nos logs.
- Não contornar assinatura, sandbox, permissões ou restrições do macOS/IsiX. Documentar os requisitos reais de instalação.
- Manter o caminho mais simples e rápido para uma V1 funcional: subprocesso Rust, pesos locais e DICOM SEG. Otimizações estruturais e novas funcionalidades vêm depois de medir e validar.

### Primeira entrega solicitada ao Codex

Começar pela auditoria dos repositórios, estrutura inicial do projeto e prova de funcionamento do executável Rust. Depois, avançar para o plugin mínimo e a integração, seguindo os critérios de aceitação. Se não houver acesso ao Mac ou aos recursos necessários, entregar as partes implementáveis, scripts e testes reproduzíveis, identificando o que ainda precisa ser executado no equipamento real.

## 10. Premissas e pendências técnicas

Esta especificação consolida a arquitetura discutida, não uma implementação já compilada. O acesso ao TotalSegmentator-Swift, a versão exata do SDK, as capacidades efetivas do CLI do RDS no macOS, o formato de saída espacial, o controle de overlays por plugin, o empacotamento e as licenças individuais ainda precisam ser confirmados. As opções de interface, diretórios e nomes de módulos são propostas e podem ser ajustados após a auditoria. Nenhum tempo de inferência ou precisão clínica está garantido antes dos testes no M4.
