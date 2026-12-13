# Instalação e teste no Mac ARM64

Requisitos para compilar: Xcode com licença aceita, Rust ARM64 1.95 ou mais recente e as cópias upstream em `Dependencies/upstream/`. O egui 0.36 do RDS exige Rust 1.95. O primeiro build também baixa o DICOM-Rust pela tag `v0.1.0` do GitHub, fixada no `Cargo.lock` do patch. Use IsiXPluginTemplate no commit `0d16687901b903f67b1bc10de12685587bb1606a` e RDS no commit `f99236cc15ff6783cb4f8a703be6b63901306d80`. Para carregar o bundle, use uma edição do IsiX com suporte a plugins. A edição da Mac App Store não carrega plugins segundo o template.

Em um clone novo, prepare as duas dependências nos commits fixados.

```sh
git clone https://github.com/fdalto/AI-RUST-IsiX-Plugin.git
cd AI-RUST-IsiX-Plugin

fetch_dependency() {
    repo_path="Dependencies/upstream/$1"
    mkdir -p "$repo_path"
    git -C "$repo_path" init -q &&
    git -C "$repo_path" fetch --depth 1 "$2" "$3" &&
    git -C "$repo_path" checkout --detach FETCH_HEAD
}

fetch_dependency IsiXPluginTemplate https://github.com/ThalesMMS/IsiXPluginTemplate.git 0d16687901b903f67b1bc10de12685587bb1606a
fetch_dependency rust-dicom-station https://github.com/alexprotom/rust-dicom-station.git f99236cc15ff6783cb4f8a703be6b63901306d80
```

Compile com o Xcode completo. Se a seleção ativa do macOS apontar para Command Line Tools, use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer Scripts/build-plugin.sh`.

```sh
Scripts/build-plugin.sh
Scripts/build-engine.sh
# Encerre o IsiX antes de instalar
Scripts/install.sh
Scripts/provision-models.sh
# Opcional: pesos para o modelo de 1,5 mm
Scripts/provision-models.sh total
```

O instalador oficial do template registra o bundle na pasta de plugins do usuário. O executável e os pesos ficam em `~/Library/Application Support/TotalSegmentator-IsiX/`. O provisionamento precisa de rede. Reserve 1 GiB livre para o modelo de 3 mm e 3 GiB para provisionar os cinco pesos do modelo de 1,5 mm, cujo download soma cerca de 1,17 GB. A assinatura ad hoc é destinada ao ambiente local.

Abra ou reinicie o IsiX, abra uma série TC clássica com uma única fase e selecione **Plugins → Outros → AI-RUST-IsiX-Plugin**. Escolha **Categoria**, **Modelo TC** e **GPU (Metal)** ou **CPU**. Para pesos ausentes, clique em **Instalar pesos**. O painel estima o tamanho restante do download. Com os pesos disponíveis, clique em **Executar segmentação**. O DICOM SEG é importado no estudo da série selecionada quando a janela foi aberta.

| Categoria | Modelos disponíveis |
| --- | --- |
| Abdome / pelve | Segmentos hepáticos (Couinaud), vasos e tumores hepáticos, lesões hepáticas, VISTA-3D lesões, cistos renais, músculos abdominais, cavidades do tronco e implante de quadril |
| Coluna | Corpos vertebrais e discos, corpos vertebrais por nível |
| Tórax | Lobos pulmonares (Lungmask), vasos e vias aéreas, derrames pleural e pericárdico, nódulos pulmonares |
| Crânio | Hemorragia intracerebral, partes dos ventrículos cerebrais |
| Anatomia geral | TotalSegmentator v2 e v3 (6, 3 e 1,5 mm), v3 Small (3 e 1,5 mm), contorno corporal (6 e 1,5 mm), MONAI (3 e 1,5 mm), CT-FM e VISTA-3D |

Para provisionar por terminal, use `Scripts/provision-models.sh --list` para consultar os IDs e `Scripts/provision-models.sh ID_MODELO` para instalar os pesos correspondentes. O catálogo inclui VISTA-3D sob NVIDIA Open Model License. As tarefas com chave TotalSegmentator ou licença de pesos exclusivamente não comercial ficam fora deste catálogo.

## Ajustar GPU

Com os pesos disponíveis, selecione **GPU (Metal)** e clique em **Ajustar GPU**. O ajuste roda offline em um volume sintético e pode demorar na primeira vez. Ele usa f32 por padrão. Para ajustar f16 nos modelos compatíveis, marque **Meia precisão** antes de clicar. O ajuste é opcional. As formas de tensor encontradas pela primeira vez também são medidas durante a segmentação.

Ao instalar pesos pelo painel com GPU selecionada, o ajuste começa em f32 e segue para f16 se o modelo for compatível e o primeiro ajuste terminar com sucesso. Com CPU selecionada, a instalação termina ao preparar os pesos. **Cancelar** interrompe a etapa em andamento. O painel indica qual precisão falhou ou foi cancelada e quais já terminaram. Os pesos instalados ficam disponíveis para execução ou para uma nova tentativa de ajuste.

O script `Scripts/provision-models.sh` instala os pesos e solicita os ajustes em f32 e f16. O motor ignora o ajuste f16 para modelos incompatíveis. Para ajustar manualmente uma instalação existente pelo terminal, execute o motor com `warmup DIR_PESOS gpu ID_MODELO`. Use `gpu-half` para um modelo compatível em f16.

## Perfil anatômico

Nas variantes TotalSegmentator Total v2 e v3, **Automático** sugere um perfil pela descrição da série e do estudo. As duas descrições podem reforçar a mesma região. Se faltarem termos reconhecidos ou houver várias regiões, o painel sugere **Completo**. Você pode substituir a escolha antes da execução.

| Perfil | Estruturas de saída | Submodelos do Total v2 a 1,5 mm |
| --- | --- | --- |
| Crânio | Encéfalo como estrutura única e crânio | Músculos e ossos, que também contém essas classes |
| Abdome / pelve | Órgãos abdominais e pélvicos, aorta e vasos selecionados | Órgãos e cardiovascular |
| Tórax | Pulmões, via aérea, coração, vasos torácicos selecionados, costelas e esterno | Órgãos, cardiovascular e costelas |
| Coluna | Vértebras, sacro e medula espinhal | Vértebras e músculos e ossos |
| Completo | Todas as estruturas encontradas | Os cinco submodelos |

Nas variantes multipartes, o motor pula as redes irrelevantes para o perfil. Nas variantes de rede única, o perfil filtra a saída. O DICOM SEG e a revisão colorida usam as classes do perfil selecionado. Nos demais modelos, são usadas as classes próprias de cada tarefa.

## Conferir a segmentação no IsiX

Depois de executar, use **Mostrar SEG no Finder** para localizar `seg.dcm`. O plugin guarda também `result.json`, com os UIDs de associação e tempos do motor. Por padrão, cada execução fica em uma pasta própria sob `~/Library/Application Support/TotalSegmentator-IsiX/Results/`, agrupada por estudo. **Escolher pasta de saída…** permite usar a pasta de trabalho do caso, fora do armazenamento gerenciado do IsiX. As cópias DICOM e os metadados podem conter dados do estudo e devem ficar em armazenamento local autorizado.

Marque **Gerar série de revisão com overlay colorido** antes de executar. A opção vem desmarcada. Após a importação automática no estudo, a revisão abre no IsiX com o nome da série original seguido do sufixo do modelo. Exemplos incluem `_TotalSegmentator_v2_3mm`, `_TotalSegmentator_v3_3mm` e `_MONAI_3mm`. Para reabri-la na mesma sessão, pressione **Control + Shift + R** com a TC de origem em foco ou use **Abrir revisão** no painel. Também é possível abrir a série na lista do estudo. A revisão é uma série Secondary Capture com cores gravadas nos pixels, janela fixa de partes moles (centro 40 UH, largura 400 UH) e mistura de 60% da intensidade da TC com 40% da cor do segmento. O DICOM SEG independente preserva as máscaras editáveis e as referências à série original.

Abra a TC original no visualizador 2D pela lista do exame. Clique com o botão direito diretamente sobre um corte e procure **Superfícies SEG…** perto do fim do menu de contexto. Para ir direto à pasta, clique em **Copiar pasta do SEG** no plugin. No painel **Superfícies SEG**, clique em **Importar SEG…**, pressione **⌘⇧G**, cole o caminho com **⌘V**, confirme com Enter e selecione `seg.dcm`. **Mostrar SEG no Finder** também localiza o arquivo. Confira as estruturas no painel e a correspondência da máscara em vários cortes da TC. O log da janela registra os tempos, a gravação do arquivo, a resposta da importação na base e quantos registros a consulta da série retornou.

## Teste local do motor

```sh
Scripts/build-engine.sh test
Scripts/smoke-test.sh "/caminho/da/tc-anonimizada" gpu
Scripts/smoke-test.sh "/caminho/da/tc-anonimizada" cpu
RDS_AUTOSEG_TIMES=1 Scripts/smoke-test.sh "/caminho/da/tc-anonimizada" gpu total abdomen
```

O diretório de entrada deve conter somente os arquivos `.dcm` dos cortes da série. O teste imprime tempos, backend e memória reportada por `time -l` e remove a saída temporária. Com `RDS_AUTOSEG_TIMES=1`, o RDS detalha carregamento dos pesos, grade e tempo de inferência por etapa. Para comparar os modelos, use a mesma série e o mesmo backend. Repita com a rede desligada depois do provisionamento. Para testar os artefatos sem instalá-los, forneça `ISIX_ENGINE` e `ISIX_MODELS` nos scripts de provisionamento e teste.

## Diagnóstico

- Se o menu não aparecer, verifique a edição do IsiX, o bundle instalado, sua assinatura e a aprovação das capacidades no host.
- Se os pesos estiverem ausentes, clique em **Instalar pesos** no painel.
- Em caso de geometria incompatível, confirme que a série tem cortes clássicos com a mesma orientação e espaçamento regular.
- Se Metal falhar, execute explicitamente em CPU e registre o backend selecionado e o erro ao reproduzir.
