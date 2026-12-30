use crate::{
    domain::{MODELS, Recipe},
    library::Library,
};
use anyhow::{Result, ensure};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Tuning {
    pub steps: u16,
    pub guidance: f32,
    #[serde(default = "lm_guidance")]
    pub lm_guidance: f32,
    #[serde(default)]
    pub fill_duration: bool,
    pub temperature: f32,
    pub top_p: f32,
    pub top_k: u16,
    pub sampler: String,
    pub shift: f32,
    pub thinking: bool,
    pub streaming: bool,
    pub normalize: bool,
    pub meter: String,
}

fn lm_guidance() -> f32 {
    1.7
}

impl Tuning {
    pub fn defaults(id: &str) -> Self {
        let flash = id == "flash";
        let turbo = id.ends_with("turbo");
        let minimax = crate::models::is_minimax(id);
        let stable = crate::models::is_stable_audio(id);
        Self {
            lm_guidance: lm_guidance(),
            fill_duration: minimax,
            steps: if minimax {
                30
            } else if flash {
                16
            } else if turbo || stable {
                8
            } else {
                50
            },
            guidance: if minimax {
                1.7
            } else if flash || turbo || stable {
                1.0
            } else {
                7.0
            },
            temperature: if flash { 1.0 } else { 0.85 },
            top_k: if minimax {
                50
            } else if flash {
                100
            } else {
                0
            },
            top_p: if flash { 0.95 } else { 0.9 },
            sampler: if stable {
                "pingpong"
            } else if minimax {
                "euler"
            } else if flash {
                "midpoint"
            } else {
                "ode"
            }
            .into(),
            shift: if turbo { 3.0 } else { 1.0 },
            thinking: !minimax && !stable,
            streaming: !minimax && !stable,
            normalize: true,
            meter: String::new(),
        }
    }
    pub fn validate(&self, id: &str) -> Result<()> {
        ensure!(MODELS.iter().any(|m| m.0 == id), "Unknown model.");
        let flash = id == "flash";
        let turbo = id.ends_with("turbo");
        if crate::models::is_stable_audio(id) {
            ensure!(
                (1..=100).contains(&self.steps),
                "Choose 1 to 100 inference steps."
            );
            ensure!(
                self.sampler == "pingpong" && self.guidance == 1.0 && !self.thinking,
                "Stable Audio 3 uses the distilled sampler with fixed guidance and no planner."
            );
            return Ok(());
        }
        if crate::models::is_minimax(id) {
            ensure!(
                id != "minimax-gguf" || self.steps >= 2,
                "MiniMax GGUF requires at least 2 inference steps."
            );
            ensure!(
                (1..=100).contains(&self.steps),
                "Choose 1 to 100 inference steps."
            );
            ensure!(
                (1.0..=5.0).contains(&self.lm_guidance) && (1.0..=5.0).contains(&self.guidance),
                "MiniMax guidance must be between 1 and 5."
            );
            ensure!(
                (1..=100).contains(&self.top_k),
                "Choose a Top K between 1 and 100."
            );
            ensure!(self.sampler == "euler", "MiniMax uses the Euler sampler.");
            return Ok(());
        }
        let max_steps = if flash {
            100
        } else if turbo {
            20
        } else {
            200
        };
        ensure!(
            (1..=max_steps).contains(&self.steps),
            "Choose 1 to {max_steps} inference steps."
        );
        ensure!(
            (1.0..=if flash { 20.0 } else { 15.0 }).contains(&self.guidance),
            "Guidance is out of range."
        );
        ensure!(
            !turbo || self.guidance == 1.0,
            "Turbo models use fixed guidance."
        );
        ensure!(
            (1.0..=5.0).contains(&self.shift),
            "Shift must be between 1 and 5."
        );
        ensure!(
            (0.05..=2.0).contains(&self.temperature),
            "Temperature must be between 0.05 and 2."
        );
        ensure!(
            (0.01..=1.0).contains(&self.top_p),
            "Top P must be between 0.01 and 1."
        );
        ensure!(
            self.top_k <= 1000 && (!flash || self.top_k > 0),
            "Invalid Top K."
        );
        ensure!(
            matches!(self.meter.as_str(), "" | "2" | "3" | "4" | "6"),
            "Unsupported time signature."
        );
        ensure!(
            if flash {
                matches!(self.sampler.as_str(), "midpoint" | "euler" | "ab3")
            } else {
                matches!(self.sampler.as_str(), "ode" | "sde")
            },
            "Unsupported sampler for this model."
        );
        Ok(())
    }
}

impl Recipe {
    pub fn tuning(&self) -> Tuning {
        self.settings
            .clone()
            .unwrap_or_else(|| Tuning::defaults(&self.model))
    }
}

impl Library {
    pub fn saved_tuning(&self, id: &str) -> Result<Tuning> {
        Ok(self
            .get(&format!("model.{id}"))?
            .unwrap_or_else(|| Tuning::defaults(id)))
    }
    pub fn set_tuning(&self, id: &str, options: &Tuning) -> Result<()> {
        options.validate(id)?;
        self.set(&format!("model.{id}"), options)
    }
    pub fn tunings(&self) -> Result<Value> {
        let mut saved = json!({});
        let mut factory = json!({});
        for (id, _) in MODELS {
            saved[id] = json!(self.saved_tuning(id)?);
            factory[id] = json!(Tuning::defaults(id));
        }
        Ok(json!({"tuning":saved,"defaults":factory}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn saved_parameters_are_model_specific() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let lib = Library::open(temp.path())?;
        let mut opts = Tuning::defaults("sft");
        opts.steps = 38;
        lib.set_tuning("sft", &opts)?;
        assert_eq!(lib.saved_tuning("sft")?.steps, 38);
        assert_eq!(lib.saved_tuning("xl-sft")?.steps, 50);
        assert!(lib.set_tuning("turbo", &opts).is_err());
        for (m, _) in MODELS {
            Tuning::defaults(m).validate(m)?;
        }
        Ok(())
    }
}
