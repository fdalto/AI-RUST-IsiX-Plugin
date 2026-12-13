// Thin command-line adapter for the Rust DICOM Station inference and SEG APIs.
use std::{collections::HashSet, env, fs, path::{Path, PathBuf}, time::Instant};

use anyhow::{bail, ensure, Context, Result};
use dicom_core::VR;
use dicom_dictionary_std::tags;
use dicom_object::InMemDicomObject;
use rust_dicom_station::{
    autoseg::weights::prepare_model,
    dicom_export::{new_uid, today, ExportField, ExportParams},
    dicomfile::{open_header, open_scan},
    dicomseg::{self, SegSeries, SegWriteCtx},
    geometry::Vec3,
    loader::{self, f64s_of, str_of},
    nn::device::{keep_autotune_in, DevicePref},
    progress::Progress,
    segmentation::Segmentation,
    volume::Volume,
    zoo::{AutoModel, RunOptions},
};
use serde_json::{json, Value};

const MODEL: &str = "total_fast";
const CONTRACT: u64 = 1;

struct CatalogEntry {
    key: &'static str,
    title: &'static str,
    group: &'static str,
    profiles: bool,
}

const GENERAL: &str = "Anatomia geral";
const ABDOMEN: &str = "Abdome / pelve";
const SPINE: &str = "Coluna";
const THORAX: &str = "Tórax";
const HEAD: &str = "Crânio";

const CATALOG: &[CatalogEntry] = &[
    CatalogEntry::new(MODEL, "TotalSegmentator v2 · 3 mm", GENERAL, true),
    CatalogEntry::new("total", "TotalSegmentator v2 · 1,5 mm", GENERAL, true),
    CatalogEntry::new("total_fastest", "TotalSegmentator v2 · 6 mm", GENERAL, true),
    CatalogEntry::new("total_v3_fast", "TotalSegmentator v3 · 3 mm", GENERAL, true),
    CatalogEntry::new("total_v3", "TotalSegmentator v3 · 1,5 mm", GENERAL, true),
    CatalogEntry::new("total_v3_fastest", "TotalSegmentator v3 · 6 mm", GENERAL, true),
    CatalogEntry::new("total_v3_small_fast", "TotalSegmentator v3 Small · 3 mm", GENERAL, true),
    CatalogEntry::new("total_v3_small", "TotalSegmentator v3 Small · 1,5 mm", GENERAL, true),
    CatalogEntry::new("body_fast", "Contorno corporal · 6 mm", GENERAL, false),
    CatalogEntry::new("body", "Contorno corporal · 1,5 mm", GENERAL, false),
    CatalogEntry::new("monai_wholebody_lowres", "MONAI corpo inteiro · 3 mm", GENERAL, false),
    CatalogEntry::new("monai_wholebody", "MONAI corpo inteiro · 1,5 mm", GENERAL, false),
    CatalogEntry::new("ctfm_wholebody", "CT-FM corpo inteiro", GENERAL, false),
    CatalogEntry::new("vista3d", "VISTA-3D · NVIDIA Open Model License", GENERAL, false),
    CatalogEntry::new("liver_segments", "Segmentos hepáticos (Couinaud)", ABDOMEN, false),
    CatalogEntry::new("liver_vessels", "Vasos e tumores hepáticos", ABDOMEN, false),
    CatalogEntry::new("liver_lesions", "Lesões hepáticas", ABDOMEN, false),
    CatalogEntry::new("vista3d_lesions", "VISTA-3D lesões · NVIDIA Open Model License", ABDOMEN, false),
    CatalogEntry::new("kidney_cysts", "Cistos renais", ABDOMEN, false),
    CatalogEntry::new("abdominal_muscles", "Músculos abdominais", ABDOMEN, false),
    CatalogEntry::new("trunk_cavities", "Cavidades do tronco", ABDOMEN, false),
    CatalogEntry::new("hip_implant", "Implante de quadril", ABDOMEN, false),
    CatalogEntry::new("vertebrae_body", "Corpos vertebrais e discos", SPINE, false),
    CatalogEntry::new("vertebrae_pp", "Corpos vertebrais por nível", SPINE, false),
    CatalogEntry::new("lungmask_lobes_r231", "Lobos pulmonares (Lungmask)", THORAX, false),
    CatalogEntry::new("lung_vessels", "Vasos pulmonares e vias aéreas", THORAX, false),
    CatalogEntry::new("pleural_pericard_effusion", "Derrames pleural e pericárdico", THORAX, false),
    CatalogEntry::new("lung_nodules", "Nódulos pulmonares", THORAX, false),
    CatalogEntry::new("cerebral_bleed", "Hemorragia intracerebral", HEAD, false),
    CatalogEntry::new("ventricle_parts", "Partes dos ventrículos cerebrais", HEAD, false),
];

impl CatalogEntry {
    const fn new(key: &'static str, title: &'static str, group: &'static str, profiles: bool) -> Self {
        Self { key, title, group, profiles }
    }

    fn model(&self) -> Result<AutoModel> {
        AutoModel::from_key(self.key).context("catalog")
    }
}

// Half precision changes the nnU-Net networks only; the other engines run in
// f32 whatever the device asks.
fn runs_in_half(model: &AutoModel) -> bool {
    matches!(model, AutoModel::Nn(_))
}

fn catalog_entry(key: &str) -> Result<&'static CatalogEntry> {
    CATALOG.iter().find(|entry| entry.key == key).context("unsupported model")
}

fn catalog(root: &Path) -> Result<Value> {
    let models = CATALOG.iter().map(|entry| {
        let model = entry.model()?;
        let classes = match model {
            AutoModel::Vista(variant) => variant.output_labels().len(),
            _ => model.classes().len(),
        };
        Ok(json!({
            "key": entry.key, "title": entry.title, "group": entry.group,
            "profiles": entry.profiles, "downloadBytes": model.download_needed(None, root),
            "classes": classes, "halfPrecision": runs_in_half(&model),
        }))
    }).collect::<Result<Vec<_>>>()?;
    Ok(json!({ "contract": CONTRACT, "models": models }))
}

fn provision(root: &Path, model: AutoModel) -> Result<()> {
    fs::create_dir_all(root)?;
    // Models can share files. The kernel releases the lock if the process is cancelled.
    let lock = fs::OpenOptions::new().create(true).truncate(false).read(true).write(true)
        .open(root.join(".provision.lock"))?;
    lock.lock()?;
    let progress = Progress::default();
    match model {
        AutoModel::Nn(task) => {
            for spec in task.specs(None) {
                prepare_model(&spec, &root.join(spec.home.subdir()), &progress)
                    .map_err(|_| Failure("weights"))?;
            }
        }
        AutoModel::SegRes(model) => {
            rust_dicom_station::segresnet::load(model, root, &progress).map_err(|_| Failure("weights"))?;
        }
        AutoModel::Vista(model) => {
            rust_dicom_station::vista3d::load_weights(model.weights(), root, &progress)
                .map_err(|_| Failure("weights"))?;
        }
        AutoModel::Lungmask(model) => {
            for &network in model.networks() {
                rust_dicom_station::unet2d::load(network, root, &progress).map_err(|_| Failure("weights"))?;
            }
        }
    }
    ensure!(model.download_needed(None, root) == 0, Failure("weights"));
    Ok(())
}

fn main() {
    if let Err(error) = run(&env::args().skip(1).collect::<Vec<_>>()) {
        // Errors with context may contain paths or DICOM metadata.
        let code = error.downcast_ref::<Failure>().map_or("engine", |e| e.0);
        eprintln!("{code}");
        std::process::exit(match code {
            "weights" => 3, "series" => 4, "geometry" => 5, "inference" => 6,
            "empty" => 7, "export" => 8, _ => 1,
        });
    }
}

#[derive(Debug)]
struct Failure(&'static str);
impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { f.write_str(self.0) }
}
impl std::error::Error for Failure {}

fn run(args: &[String]) -> Result<()> {
    match args {
        [command, root, rest @ ..] if matches!(command.as_str(), "status" | "provision") && rest.len() <= 1 => {
            let model = catalog_entry(rest.first().map(String::as_str).unwrap_or(MODEL))?.model()?;
            if command == "provision" {
                return provision(Path::new(root), model);
            }
            println!("{}", json!({
                "contract": CONTRACT, "model": model.key(), "ready": model.download_needed(None, Path::new(root)) == 0,
                "rds": rust_dicom_station::VERSION
            }));
            Ok(())
        }
        [command, root, rest @ ..] if command == "catalog" && rest.len() <= 1 => {
            let data = catalog(Path::new(root))?.to_string();
            if let Some(output) = rest.first() {
                fs::write(output, data)?;
            } else {
                println!("{data}");
            }
            Ok(())
        }
        [command, directory, manifest] if command == "manifest" => {
            write_manifest(Path::new(directory), Path::new(manifest))
        }
        [command, root, device, manifest, output] if command == "segment" => {
            let device = device_pref(device)?;
            keep_autotune(Path::new(root));
            segment(Path::new(root), device, Path::new(manifest), Path::new(output))
        }
        [command, root, device, rest @ ..] if command == "warmup" && rest.len() <= 1 => {
            let device = device_pref(device)?;
            keep_autotune(Path::new(root));
            warmup(Path::new(root), device, rest.first().map(String::as_str).unwrap_or(MODEL))
        }
        _ => bail!("usage"),
    }
}

// `gpu-half` runs the nnU-Net networks in f16 (the RDS's `RDS_GPU_HALF`, read
// once, when the first network is put on the GPU). The argument decides it,
// not the caller's environment. Called before any thread is started.
fn device_pref(device: &str) -> Result<DevicePref> {
    let (device, half) = match device {
        "cpu" => (DevicePref::Cpu, false),
        "gpu" => (DevicePref::Gpu, false),
        "gpu-half" => (DevicePref::Gpu, true),
        _ => bail!("device"),
    };
    if half { std::env::set_var("RDS_GPU_HALF", "1") } else { std::env::remove_var("RDS_GPU_HALF") }
    Ok(device)
}

// The precision the network ran in, for the result.
fn precision(model: &AutoModel, device: &str) -> &'static str {
    let half = std::env::var("RDS_GPU_HALF").is_ok_and(|value| value == "1");
    if half && runs_in_half(model) && device.starts_with("GPU") { "f16" } else { "f32" }
}

// The GPU kernels are chosen by measuring candidates on the first use of each
// shape. The results stay beside the weights, where `warmup` fills them once,
// instead of the system cache folder, which macOS may empty.
fn keep_autotune(root: &Path) {
    let cache = root.join("cubecl-autotune");
    if fs::create_dir_all(&cache).is_ok() {
        keep_autotune_in(&cache);
    }
}

// Runs a model once on a synthetic CT so that the kernel measurements happen
// here, right after the weights are installed, and not in the first
// segmentation of an exam. The networks always see their own patch shape, so
// one window of each sub-model meets every shape a real series will.
fn warmup(root: &Path, device: DevicePref, key: &str) -> Result<()> {
    let start = Instant::now();
    let model = catalog_entry(key)?.model()?;
    if std::env::var_os("RDS_GPU_HALF").is_some() && !runs_in_half(&model) {
        // Nothing to measure: this model has no f16 kernels.
        println!("{}", json!({ "contract": CONTRACT, "model": key, "precision": "f32", "seconds": 0.0 }));
        return Ok(());
    }
    if model.download_needed(None, root) != 0 { return Err(Failure("weights").into()); }
    let volume = warmup_volume();
    let options = RunOptions { device, parts: None };
    let result = model.run(&volume, &options, root, &Progress::default()).map_err(|_| Failure("inference"))?;
    println!("{}", json!({
        "contract": CONTRACT, "model": key, "backend": result.device,
        "precision": precision(&model, &result.device), "seconds": start.elapsed().as_secs_f64()
    }));
    Ok(())
}

// A 192 mm cube at 1.5 mm: air around a water ellipsoid with a bone column.
fn warmup_volume() -> Volume {
    let n = 128;
    let mut volume = Volume::empty();
    volume.dims = [n, n, n];
    volume.spacing = [1.5; 3];
    volume.row_dir = Vec3::new(1.0, 0.0, 0.0);
    volume.col_dir = Vec3::new(0.0, 1.0, 0.0);
    volume.normal = Vec3::new(0.0, 0.0, 1.0);
    volume.frame_of_reference_uid = "2.25.1".into();
    let c = (n as f64 - 1.0) / 2.0;
    volume.data = (0..n * n * n).map(|index| {
        let (i, j, k) = (index % n, index / n % n, index / (n * n));
        let (x, y, z) = ((i as f64 - c) / c, (j as f64 - c) / c, (k as f64 - c) / c);
        if x * x + (y * 1.4).powi(2) > 0.81 || z.abs() > 0.95 {
            -1000
        } else if x * x + (y - 0.4).powi(2) < 0.01 {
            700
        } else {
            40
        }
    }).collect();
    (volume.min_value, volume.max_value) = (-1000, 700);
    volume
}

// Local smoke test entry point for a directory containing only one CT series.
fn write_manifest(directory: &Path, manifest: &Path) -> Result<()> {
    let mut files = fs::read_dir(directory)?
        .collect::<std::io::Result<Vec<_>>>()?;
    files.sort_by_key(|file| file.file_name());
    let mut identity = None;
    let mut instances = Vec::new();
    for file in files {
        let path = file.path();
        if !file.file_type()?.is_file()
            || path.extension().and_then(|x| x.to_str()) != Some("dcm")
        {
            continue;
        }
        let object = open_scan(&path).map_err(|_| Failure("series"))?;
        let study = str_of(&object, tags::STUDY_INSTANCE_UID).ok_or(Failure("series"))?;
        let series = str_of(&object, tags::SERIES_INSTANCE_UID).ok_or(Failure("series"))?;
        let pair = (study, series);
        if identity.get_or_insert_with(|| pair.clone()) != &pair {
            return Err(Failure("series").into());
        }
        let uid = str_of(&object, tags::SOP_INSTANCE_UID).ok_or(Failure("series"))?;
        let absolute = path.canonicalize()?;
        instances.push(json!({ "uid": uid, "path": absolute }));
    }
    let (study, series) = identity.ok_or(Failure("series"))?;
    let input = json!({ "contract": CONTRACT, "study": study, "series": series, "instances": instances });
    read_slices(&input).map_err(|_| Failure("series"))?;
    fs::write(manifest, serde_json::to_vec(&input)?)?;
    Ok(())
}

fn string<'a>(value: &'a Value, key: &str) -> Result<&'a str> {
    value[key].as_str().filter(|s| !s.is_empty()).context("manifest")
}

/// Resolve profile names against the engine's class table, then let the
/// registry decide which high-resolution networks produce those labels.
fn profile_labels(model: &AutoModel, profile: &str) -> Result<Vec<u8>> {
    let names = model.classes();
    if profile == "full" {
        return Ok(Vec::new());
    }
    ensure!(matches!(profile, "head" | "abdomen" | "thorax" | "spine"), "unsupported profile");
    let labels: Vec<u8> = names.iter().enumerate().filter_map(|(index, name)| {
        let selected = match profile {
            "head" => matches!(*name, "brain" | "skull"),
            "abdomen" => matches!(*name,
                "spleen" | "kidney_right" | "kidney_left" | "gallbladder" | "liver"
                | "stomach" | "pancreas" | "adrenal_gland_right" | "adrenal_gland_left"
                | "small_bowel" | "duodenum" | "colon" | "urinary_bladder" | "prostate"
                | "kidney_cyst_left" | "kidney_cyst_right" | "aorta" | "inferior_vena_cava"
                | "portal_vein_and_splenic_vein" | "iliac_artery_left" | "iliac_artery_right"
                | "iliac_vena_left" | "iliac_vena_right"),
            "thorax" => name.starts_with("lung_") || name.starts_with("rib_") || matches!(*name,
                "trachea" | "esophagus" | "heart" | "aorta" | "pulmonary_vein"
                | "brachiocephalic_trunk" | "subclavian_artery_right" | "subclavian_artery_left"
                | "brachiocephalic_vein_left" | "brachiocephalic_vein_right" | "atrial_appendage_left"
                | "superior_vena_cava" | "sternum" | "costal_cartilages"),
            "spine" => name.starts_with("vertebrae_") || matches!(*name, "sacrum" | "spinal_cord"),
            _ => unreachable!(),
        };
        selected.then_some((index + 1) as u8)
    }).collect();
    ensure!(!labels.is_empty(), "profile has no registered labels");
    Ok(labels)
}

fn retain_profile(result: &mut rust_dicom_station::autoseg::AutosegResult, labels: &[u8]) {
    if labels.is_empty() {
        return;
    }
    let mut allowed = [false; 256];
    for &label in labels {
        allowed[label as usize] = true;
    }
    result.organs.retain(|organ| allowed[organ.label as usize]);
    for voxel in &mut result.labels {
        if !allowed[*voxel as usize] {
            *voxel = 0;
        }
    }
}

fn segment(root: &Path, device: DevicePref, manifest: &Path, output: &Path) -> Result<()> {
    let input = Instant::now();
    let manifest: Value = serde_json::from_slice(&fs::read(manifest)?)
        .map_err(|_| Failure("series"))?;
    let entry = catalog_entry(manifest["model"].as_str().unwrap_or(MODEL))?;
    let model = entry.model()?;
    let profile = manifest["profile"].as_str().unwrap_or("full");
    ensure!(entry.profiles || profile == "full", "unsupported profile for model");
    let wanted = profile_labels(&model, profile)?;
    let parts = model.parts_holding(&wanted);
    if model.download_needed(parts.as_deref(), root) != 0 { return Err(Failure("weights").into()); }
    let (study_uid, series_uid, slices) = read_slices(&manifest).map_err(|_| Failure("series"))?;
    let paths: Vec<_> = slices.iter().map(|slice| slice.path.clone()).collect();
    let progress = Progress::default();
    let study = loader::load_files(&paths, "IsiX", &progress).map_err(|_| Failure("series"))?;
    let volume = &study.volume;
    let series = study.series.get(study.active_series).ok_or(Failure("series"))?;
    // A slice the reader could not decode is left out of the volume; the
    // series is then incomplete, not misplaced.
    if series.uid != series_uid || series.study_uid != study_uid || volume.dims[2] != slices.len() {
        return Err(Failure("series").into());
    }
    let uids = ordered_uids(volume, slices).map_err(|_| Failure("geometry"))?;
    let load_seconds = input.elapsed().as_secs_f64();

    install_progress(output);
    let submodels: Vec<_> = model.part_names().into_iter().enumerate()
        .filter_map(|(index, name)| parts.as_ref().is_none_or(|p| p[index]).then_some(name))
        .collect();
    let options = RunOptions { device, parts };
    let mut result = model.run(volume, &options, root, &progress).map_err(|_| Failure("inference"))?;
    if result.labels.len() != volume.data.len() { return Err(Failure("geometry").into()); }
    retain_profile(&mut result, &wanted);
    if result.organs.is_empty() { return Err(Failure("empty").into()); }

    let export = Instant::now();
    let ids: Vec<_> = result.organs.iter().map(|o| o.label).collect();
    let label = format!("TotalSegmentator {}", entry.key);
    let mut seg = SegSeries::new(label, volume.grid(), series_uid.into(), study_uid.into());
    seg.segs = result.organs.iter().map(|organ| {
        Segmentation::new(organ.name.to_string(), organ.color, [0; 3])
    }).collect();
    let source = open_header(&paths[0]).map_err(|_| Failure("series"))?;
    let params = seg_identity(ExportParams::for_study(&study), &source);
    let review_description = review_description(&source, entry.key);
    let (date, time) = today();
    let context = SegWriteCtx {
        study_uid, for_uid: &volume.frame_of_reference_uid, date: &date, time: &time,
        series_number: 9001, image_series_uid: series_uid, image_sop_uids: &uids,
        params: &params, series_uid: &seg.series_instance_uid, series_description: &seg.label,
    };
    dicomseg::write_label_map(&seg, &context, &result.labels, &ids, &output.join("seg.dcm")).map_err(|_| Failure("export"))?;
    // Optional review pixels on the validated source lattice, in the same SOP order.
    let mut preview_series = None;
    let preview = if output.join("preview.request").is_file() {
        match write_preview(volume, &result.labels, &seg, &ids, output) {
            Ok(()) => {
                preview_series = Some(new_uid());
                "ready"
            }
            Err(_) => "failed",
        }
    } else {
        "off"
    };
    let metadata = json!({
        "contract": CONTRACT, "study": study_uid, "series": series_uid,
        "segSeries": seg.series_instance_uid, "model": model.key(), "profile": profile,
        "submodels": submodels, "backend": result.device, "precision": precision(&model, &result.device),
        "loadSeconds": load_seconds, "inferenceSeconds": result.elapsed_secs,
        "exportSeconds": export.elapsed().as_secs_f64(),
        "preview": preview, "previewSeries": preview_series, "previewDescription": review_description, "dimensions": volume.dims, "orderedSOPs": uids,
        "spacing": volume.spacing,
        "orientation": [volume.row_dir.x, volume.row_dir.y, volume.row_dir.z,
                        volume.col_dir.x, volume.col_dir.y, volume.col_dir.z],
        "positions": (0..volume.dims[2]).map(|k| {
            let position = volume.voxel_to_patient(0.0, 0.0, k as f64);
            [position.x, position.y, position.z]
        }).collect::<Vec<_>>()
    });
    fs::write(output.join("result.json"), serde_json::to_vec(&metadata)?)?;
    Ok(())
}

// Export only known inference milestones and numeric tile counters. Raw RDS
// messages may contain DICOM paths and should not enter the plugin log.
fn install_progress(output: &Path) {
    use std::{sync::Mutex, time::Duration};
    let destination = output.join("progress.txt");
    let staging = output.join("progress.tmp");
    let last = Mutex::new((String::new(), Instant::now()));
    rust_dicom_station::progress::set_trail(Box::new(move |message| {
        let (stage, text) = if let Some((head, tile)) = message.split_once(": tile ")
            .or_else(|| message.split_once(": window "))
            .or_else(|| message.split_once(": slice "))
        {
            let valid_counter = |value: &str| {
                value.split_once('/').is_some_and(|(a, b)| {
                    a.parse::<usize>().is_ok() && b.parse::<usize>().is_ok()
                })
            };
            if !head.starts_with("Segmenting (") || !valid_counter(tile) {
                return;
            }
            let part = head.rsplit_once("model ").map(|(_, number)| number);
            match part {
                Some(number) if valid_counter(number) =>
                    (format!("part {number}"), format!("Submodelo {number} · bloco {tile}")),
                None => ("tiles".into(), format!("Inferência · bloco {tile}")),
                _ => return,
            }
        } else {
            let text = if message.starts_with("Loading weights (") {
                "Carregando pesos…"
            } else if message.starts_with("Resampling volume to ") || message == "Preparing the volume" {
                "Preparando a grade de inferência…"
            } else if message == "Mapping labels back to the scan grid" {
                "Retornando as máscaras à grade da TC…"
            } else if message == "Choosing the compute device" {
                "Preparando o backend de inferência…"
            } else {
                return;
            };
            (text.to_string(), text.to_string())
        };
        if let Ok(mut last) = last.lock() {
            if last.0 == stage && last.1.elapsed() < Duration::from_secs(2) {
                return;
            }
            if fs::write(&staging, text).and_then(|_| fs::rename(&staging, &destination)).is_ok() {
                *last = (stage, Instant::now());
            }
        }
    }));
}

// IsiX matches on both StudyInstanceUID and a patient key derived from
// the source's name, ID and birth date. Preserve the original identifiers.
fn seg_identity(mut params: ExportParams, source: &InMemDicomObject) -> ExportParams {
    for (tag, name, vr) in [
        (tags::PATIENT_NAME, "PatientName", VR::PN),
        (tags::PATIENT_ID, "PatientID", VR::LO),
        (tags::ISSUER_OF_PATIENT_ID, "IssuerOfPatientID", VR::LO),
        (tags::PATIENT_BIRTH_DATE, "PatientBirthDate", VR::DA),
        (tags::PATIENT_SEX, "PatientSex", VR::CS),
        (tags::STUDY_ID, "StudyID", VR::SH),
        (tags::STUDY_DESCRIPTION, "StudyDescription", VR::LO),
        (tags::STUDY_DATE, "StudyDate", VR::DA),
        (tags::STUDY_TIME, "StudyTime", VR::TM),
        (tags::ACCESSION_NUMBER, "AccessionNumber", VR::SH),
        (tags::REFERRING_PHYSICIAN_NAME, "ReferringPhysicianName", VR::PN),
        (tags::INSTITUTION_NAME, "InstitutionName", VR::LO),
        (tags::TIMEZONE_OFFSET_FROM_UTC, "TimezoneOffsetFromUTC", VR::SH),
    ] {
        let value = str_of(source, tag).unwrap_or_default();
        if let Some(field) = params.fields.iter_mut().find(|field| field.tag == tag) {
            field.value = value;
        } else if !value.is_empty() {
            params.fields.push(ExportField {
                tag, name, vr, suggested: value.clone(), value, enabled: true,
            });
        }
    }
    params
}

fn review_description(source: &InMemDicomObject, model: &str) -> String {
    let suffix = match model {
        "total_fast" => "TotalSegmentator_v2_3mm",
        "total" => "TotalSegmentator_v2_1.5mm",
        "total_fastest" => "TotalSegmentator_v2_6mm",
        "total_v3_fast" => "TotalSegmentator_v3_3mm",
        "total_v3" => "TotalSegmentator_v3_1.5mm",
        "total_v3_fastest" => "TotalSegmentator_v3_6mm",
        "total_v3_small_fast" => "TotalSegmentator_v3_Small_3mm",
        "total_v3_small" => "TotalSegmentator_v3_Small_1.5mm",
        "body_fast" => "TotalSegmentator_Body_6mm",
        "body" => "TotalSegmentator_Body_1.5mm",
        "monai_wholebody_lowres" => "MONAI_3mm",
        "monai_wholebody" => "MONAI_1.5mm",
        key => key,
    };
    let original = str_of(source, tags::SERIES_DESCRIPTION)
        .or_else(|| str_of(source, tags::PROTOCOL_NAME))
        .unwrap_or_else(|| "TC".into());
    let prefix: String = original.chars()
        .map(|character| if character == '\\' || character.is_control() { ' ' } else { character })
        .take(64 - 1 - suffix.len())
        .collect();
    format!("{}_{suffix}", prefix.trim_end())
}

#[cfg(test)]
#[test]
fn review_names_keep_distinct_suffixes_with_long_source_descriptions() {
    let mut source = InMemDicomObject::new_empty();
    source.put(dicom_core::DataElement::new(tags::SERIES_DESCRIPTION, VR::LO, "測".repeat(70)));
    let names: HashSet<_> = CATALOG.iter().map(|entry| review_description(&source, entry.key)).collect();
    assert_eq!(names.len(), CATALOG.len());
    assert!(names.iter().all(|name| name.chars().count() == 64));
    assert_eq!(review_description(&InMemDicomObject::new_empty(), "monai_wholebody"), "TC_MONAI_1.5mm");
}

fn write_preview(volume: &Volume, labels: &[u8], seg: &SegSeries, ids: &[u8], output: &Path) -> Result<()> {
    use std::io::{BufWriter, Write};

    let mut colors = [[0; 3]; 256];
    for (&id, segment) in ids.iter().zip(&seg.segs) {
        colors[id as usize] = segment.color;
    }
    let mut writer = BufWriter::new(fs::File::create(output.join("preview.rgba"))?);
    for (&hu, &label) in volume.data.iter().zip(labels) {
        // Fixed soft-tissue window, center 40 HU and width 400 HU.
        let gray = ((i32::from(hu) + 160).clamp(0, 400) * 255 / 400) as u8;
        let rgb = if label == 0 {
            [gray; 3]
        } else {
            colors[label as usize].map(|c| ((u16::from(gray) * 3 + u16::from(c) * 2) / 5) as u8)
        };
        writer.write_all(&[rgb[0], rgb[1], rgb[2], 255])?;
    }
    writer.flush()?;
    Ok(())
}

struct Slice {
    path: PathBuf,
    uid: String,
    frame: String,
    rows: usize,
    columns: usize,
    position: Vec3,
    row: Vec3,
    column: Vec3,
    spacing: [f64; 2],
}

fn vector(values: &[f64]) -> Vec3 { Vec3::new(values[0], values[1], values[2]) }

fn read_slices(input: &Value) -> Result<(&str, &str, Vec<Slice>)> {
    ensure!(input["contract"].as_u64() == Some(CONTRACT));
    let study = string(input, "study")?;
    let series = string(input, "series")?;
    let instances = input["instances"].as_array().context("instances")?;
    ensure!(instances.len() >= 2);
    let mut seen = HashSet::new();
    let mut slices = Vec::with_capacity(instances.len());
    for item in instances {
        let path = PathBuf::from(string(item, "path")?);
        let uid = string(item, "uid")?;
        ensure!(path.is_absolute() && seen.insert(uid));
        let object = open_scan(&path)?;
        ensure!(str_of(&object, tags::STUDY_INSTANCE_UID).as_deref() == Some(study));
        ensure!(str_of(&object, tags::SERIES_INSTANCE_UID).as_deref() == Some(series));
        ensure!(str_of(&object, tags::SOP_INSTANCE_UID).as_deref() == Some(uid));
        ensure!(str_of(&object, tags::MODALITY).as_deref() == Some("CT"));
        ensure!(str_of(&object, tags::SOP_CLASS_UID).as_deref() == Some("1.2.840.10008.5.1.4.1.1.2"));
        ensure!(str_of(&object, tags::NUMBER_OF_FRAMES).unwrap_or_else(|| "1".into()) == "1");
        let finite = |tag, count| -> Result<Vec<f64>> {
            let values = f64s_of(&object, tag).context("geometry")?;
            ensure!(values.len() == count && values.iter().all(|x| x.is_finite()));
            Ok(values)
        };
        let position = finite(tags::IMAGE_POSITION_PATIENT, 3)?;
        let orientation = finite(tags::IMAGE_ORIENTATION_PATIENT, 6)?;
        let spacing = finite(tags::PIXEL_SPACING, 2)?;
        ensure!(spacing.iter().all(|&x| x > 0.0));
        let dimension = |tag| -> Result<usize> { Ok(object.element(tag)?.to_int::<u16>()?.into()) };
        slices.push(Slice {
            path, uid: uid.into(),
            frame: str_of(&object, tags::FRAME_OF_REFERENCE_UID).filter(|s| !s.is_empty()).context("frame")?,
            rows: dimension(tags::ROWS)?, columns: dimension(tags::COLUMNS)?,
            position: vector(&position), row: vector(&orientation), column: vector(&orientation[3..]),
            spacing: [spacing[1], spacing[0]],
        });
    }
    Ok((study, series, slices))
}

fn ordered_uids(volume: &Volume, mut slices: Vec<Slice>) -> Result<Vec<String>> {
    let [columns, rows, count] = volume.dims;
    ensure!(columns > 0 && rows > 0 && count == slices.len());
    ensure!(volume.spacing.iter().all(|x| x.is_finite() && *x > 0.0));
    slices.sort_by(|a, b| a.position.dot(volume.normal).total_cmp(&b.position.dot(volume.normal)));
    for (index, slice) in slices.iter().enumerate() {
        let expected = volume.voxel_to_patient(0.0, 0.0, index as f64);
        ensure!(slice.rows == rows && slice.columns == columns && slice.frame == volume.frame_of_reference_uid);
        ensure!(close(slice.position, expected, 0.01));
        ensure!(close(slice.row, volume.row_dir, 0.0001) && close(slice.column, volume.col_dir, 0.0001));
        ensure!(slice.spacing.iter().zip(volume.spacing).all(|(s, t)| (s - t).abs() < 0.0001));
    }
    Ok(slices.into_iter().map(|s| s.uid).collect())
}

fn close(a: Vec3, b: Vec3, tolerance: f64) -> bool {
    (a.x - b.x).abs() < tolerance && (a.y - b.y).abs() < tolerance && (a.z - b.z).abs() < tolerance
}

#[cfg(test)]
mod tests {
    use super::*;

    fn oblique_stack() -> (Volume, Vec<Slice>) {
        let mut volume = Volume::empty();
        volume.dims = [3, 5, 2];
        volume.spacing = [0.5, 0.8, 2.0];
        volume.origin = Vec3::new(30.0, -20.0, 12.0);
        volume.row_dir = Vec3::new(-1.0, 0.0, 0.0);
        volume.col_dir = Vec3::new(0.0, 0.8, 0.6);
        volume.normal = volume.row_dir.cross(volume.col_dir);
        volume.frame_of_reference_uid = "2.25.1".into();
        let slices = (0..2).rev().map(|k| Slice {
            path: PathBuf::new(),
            uid: format!("2.25.{}", k + 2),
            frame: volume.frame_of_reference_uid.clone(),
            rows: 5,
            columns: 3,
            position: volume.voxel_to_patient(0.0, 0.0, k as f64),
            row: volume.row_dir,
            column: volume.col_dir,
            spacing: [0.5, 0.8],
        }).collect();
        (volume, slices)
    }

    #[test]
    fn catalog_models_resolve_to_supported_ct_tasks() {
        use rust_dicom_station::zoo::{Licence, Modality};

        let mut keys = HashSet::new();
        for entry in CATALOG {
            assert!(keys.insert(entry.key));
            let model = entry.model().unwrap();
            assert_eq!(model.key(), entry.key);
            assert_eq!(model.modality(), Modality::Ct);
            assert!(matches!(model.licence(), Licence::Apache2 | Licence::NvidiaOpenModel));
            assert!((1..=255).contains(&model.classes().len()));
            assert_eq!(runs_in_half(&model), !matches!(model, AutoModel::SegRes(_) | AutoModel::Vista(_) | AutoModel::Lungmask(_)));
            if entry.profiles {
                for profile in ["head", "abdomen", "thorax", "spine"] {
                    let labels = profile_labels(&model, profile).unwrap();
                    assert!(!labels.is_empty(), "{}: {profile}", entry.key);
                    if let Some(parts) = model.parts_holding(&labels) {
                        assert!(parts.iter().any(|part| *part));
                    }
                }
            }
        }
    }

    #[test]
    fn profiles_resolve_to_the_expected_high_resolution_networks() {
        let high = catalog_entry("total").unwrap().model().unwrap();
        let fast = catalog_entry(MODEL).unwrap().model().unwrap();
        for (profile, expected) in [
            ("head", [false, false, false, true, false]),
            ("abdomen", [true, false, true, false, false]),
            ("thorax", [true, false, true, false, true]),
            ("spine", [false, true, false, true, false]),
        ] {
            let labels = profile_labels(&high, profile).unwrap();
            assert_eq!(high.parts_holding(&labels).unwrap(), expected);
            assert_eq!(profile_labels(&fast, profile).unwrap(), labels);
            assert!(fast.parts_holding(&labels).is_none());
        }
        assert!(profile_labels(&high, "full").unwrap().is_empty());
        assert!(profile_labels(&high, "unknown").is_err());
    }

    #[test]
    fn writes_review_larger_than_the_previous_stack_limit() {
        let mut volume = Volume::empty();
        volume.dims = [512, 512, 257];
        let voxels = volume.dims.iter().product();
        volume.data = vec![40; voxels];
        let labels = vec![0; voxels];
        let seg = SegSeries::new("Test".into(), volume.grid(), "2.25.10".into(), "2.25.11".into());
        let directory = env::temp_dir().join(format!("isix-preview-test-{}", seg.series_instance_uid));
        fs::create_dir(&directory).unwrap();
        let output = write_preview(&volume, &labels, &seg, &[], &directory)
            .and_then(|_| Ok(fs::metadata(directory.join("preview.rgba"))?.len()));
        let _ = fs::remove_dir_all(directory);
        assert_eq!(output.unwrap(), 257 * 1024 * 1024);
    }

    #[test]
    fn sorts_oblique_cuts_in_engine_voxel_order() {
        let (volume, slices) = oblique_stack();
        assert_eq!(ordered_uids(&volume, slices).unwrap(), ["2.25.2", "2.25.3"]);
    }

    #[test]
    fn rejects_displaced_and_flipped_geometry() {
        let (volume, mut slices) = oblique_stack();
        slices[0].position.x += 0.5;
        assert!(ordered_uids(&volume, slices).is_err());
        let (volume, mut slices) = oblique_stack();
        slices[0].row.x *= -1.0;
        assert!(ordered_uids(&volume, slices).is_err());
    }

    #[test]
    fn writes_sparse_segments_in_spatial_plane_order() {
        let (mut volume, _) = oblique_stack();
        volume.dims[2] = 3;
        let mut seg = SegSeries::new("Test".into(), volume.grid(), "2.25.10".into(), "2.25.11".into());
        seg.segs.push(Segmentation::new("Starts late".into(), [0, 100, 200], [0; 3]));
        seg.segs.push(Segmentation::new("Starts early".into(), [200, 100, 0], [0; 3]));
        let uids = ["2.25.2".into(), "2.25.3".into(), "2.25.4".into()];
        let params = ExportParams::for_study(&Default::default());
        let context = SegWriteCtx {
            study_uid: &seg.study_uid, for_uid: &volume.frame_of_reference_uid, date: "20261206",
            time: "100000", series_number: 9001, image_series_uid: &seg.referenced_series_uid,
            image_sop_uids: &uids, params: &params, series_uid: &seg.series_instance_uid,
            series_description: &seg.label,
        };
        let path = env::temp_dir().join(format!("isix-order-test-{}.dcm", seg.series_instance_uid));
        let mut labels = vec![0; 45];
        labels[0] = 8;
        labels[16] = 7;
        labels[17] = 8;
        labels[32] = 7;
        dicomseg::write_label_map(&seg, &context, &labels, &[7, 8], &path).unwrap();
        let header = open_header(&path);
        let loaded = dicomseg::load(&path);
        let _ = fs::remove_file(&path);
        let header = header.unwrap();
        let loaded = loaded.unwrap();
        let frames = loader::items_of(&header, tags::PER_FRAME_FUNCTIONAL_GROUPS_SEQUENCE).unwrap();
        let ordered = [0, 1, 1, 2];
        assert_eq!(frames.len(), ordered.len());
        for (frame, slice) in frames.iter().zip(ordered) {
            let position = &loader::items_of(frame, tags::PLANE_POSITION_SEQUENCE).unwrap()[0];
            let coordinates = f64s_of(position, tags::IMAGE_POSITION_PATIENT).unwrap();
            assert!(close(vector(&coordinates), volume.voxel_to_patient(0.0, 0.0, slice as f64), 0.00001));
            let derivation = &loader::items_of(frame, tags::DERIVATION_IMAGE_SEQUENCE).unwrap()[0];
            let source = &loader::items_of(derivation, tags::SOURCE_IMAGE_SEQUENCE).unwrap()[0];
            assert_eq!(str_of(source, tags::REFERENCED_SOP_INSTANCE_UID).as_deref(), Some(uids[slice].as_str()));
        }
        for (index, &label) in labels.iter().enumerate() {
            assert_eq!(loaded.segs[0].mask[index] != 0, label == 7);
            assert_eq!(loaded.segs[1].mask[index] != 0, label == 8);
        }
    }

    #[test]
    fn reads_back_binary_seg_with_oblique_geometry_and_non_byte_aligned_frames() {
        let (volume, slices) = oblique_stack();
        let uids = ordered_uids(&volume, slices).unwrap();
        let mut seg = SegSeries::new("Test".into(), volume.grid(), "2.25.10".into(), "2.25.11".into());
        seg.segs.push(Segmentation::new("Left test structure".into(), [100, 150, 200], [0; 3]));
        let mut source = InMemDicomObject::new_empty();
        let identity = [
            (tags::PATIENT_NAME, VR::PN, "測試^Paciente"),
            (tags::PATIENT_ID, VR::LO, "SYNTHETIC"),
            (tags::PATIENT_BIRTH_DATE, VR::DA, "19800229"),
            (tags::STUDY_DATE, VR::DA, "20261201"),
            (tags::STUDY_TIME, VR::TM, "095500"),
            (tags::STUDY_ID, VR::SH, "ORIGINAL"),
            (tags::ACCESSION_NUMBER, VR::SH, "SYNTHETIC-1"),
        ];
        for (tag, vr, value) in identity {
            source.put(dicom_core::DataElement::new(tag, vr, value.to_string()));
        }
        source.put(dicom_core::DataElement::new(tags::SERIES_DESCRIPTION, VR::LO, "TC axial".to_string()));
        assert_eq!(review_description(&source, "total_v3_fast"), "TC axial_TotalSegmentator_v3_3mm");
        assert_eq!(review_description(&source, "monai_wholebody_lowres"), "TC axial_MONAI_3mm");
        let params = seg_identity(ExportParams::for_study(&Default::default()), &source);
        let context = SegWriteCtx {
            study_uid: &seg.study_uid, for_uid: &volume.frame_of_reference_uid, date: "20261206",
            time: "100000", series_number: 9001, image_series_uid: &seg.referenced_series_uid,
            image_sop_uids: &uids, params: &params, series_uid: &seg.series_instance_uid,
            series_description: &seg.label,
        };
        let path = env::temp_dir().join(format!("isix-test-{}.dcm", seg.series_instance_uid));
        let mut labels = vec![0; 30];
        labels[1] = 7;
        labels[23] = 7;
        dicomseg::write_label_map(&seg, &context, &labels, &[7], &path).unwrap();
        let loaded = dicomseg::load(&path);
        let header = open_header(&path);
        let _ = fs::remove_file(&path);
        let header = header.unwrap();
        assert_eq!(str_of(&header, tags::STUDY_INSTANCE_UID).as_deref(), Some(seg.study_uid.as_str()));
        for (tag, _, value) in identity {
            assert_eq!(str_of(&header, tag).as_deref(), Some(value));
        }
        let loaded = loaded.unwrap();
        assert_eq!(loaded.grid.dims, [3, 5, 2]);
        assert_eq!(loaded.referenced_series_uid, seg.referenced_series_uid);
        assert!(close(loaded.grid.row_dir, volume.row_dir, 0.0001));
        assert!(close(loaded.grid.col_dir, volume.col_dir, 0.0001));
        assert_eq!(loaded.segs[0].mask.iter().enumerate().filter_map(|(i, &v)| (v != 0).then_some(i)).collect::<Vec<_>>(), [1, 23]);
    }
}
