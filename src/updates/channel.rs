//! Stable tags stay compatible with previously shipped updaters. A beta has
//! its own tag, and its short revision must match the signed full commit.
use super::{Issue, VERSION, build, version};
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq, clap::ValueEnum)]
#[serde(rename_all = "lowercase")]
pub enum Channel {
    #[default]
    Stable,
    Beta,
}

pub(super) const COMMIT: Option<&str> = option_env!("GEN_TRACKS_COMMIT");

impl Channel {
    pub(super) fn installed() -> Self {
        match option_env!("GEN_TRACKS_CHANNEL") {
            Some("beta") => Self::Beta,
            _ => Self::Stable,
        }
    }

    pub(super) fn accepts(self, release: Self) -> bool {
        self == Self::Beta || release == Self::Stable
    }

    pub(super) fn tag(self, version: &str, number: u64, commit: &str) -> Result<String> {
        match self {
            Self::Stable => Ok(format!("v{version}-build.{number}")),
            Self::Beta => {
                ensure!(revision(commit, 40), Issue::Invalid);
                Ok(format!("v{version}-beta.{number}+g{}", &commit[..7]))
            }
        }
    }

    // GitHub can return drafts, unrelated prereleases and out-of-order builds.
    // Only compare canonical numbers. A hash is an identity, never an ordering.
    pub(super) fn order(self, tag: &str) -> Result<([u32; 3], u64)> {
        let tag = tag.strip_prefix('v').context(Issue::Invalid)?;
        let (base, digits) = match self {
            Self::Stable => tag.split_once("-build.").context(Issue::Invalid)?,
            Self::Beta => {
                let (base, suffix) = tag.split_once("-beta.").context(Issue::Invalid)?;
                let (digits, hash) = suffix.split_once("+g").context(Issue::Invalid)?;
                ensure!(revision(hash, 7), Issue::Invalid);
                (base, digits)
            }
        };
        let number: u64 = digits.parse().context(Issue::Invalid)?;
        ensure!(number > 0 && number.to_string() == digits, Issue::Invalid);
        Ok((version(base)?, number))
    }
}

fn revision(s: &str, size: usize) -> bool {
    s.len() == size
        && s.bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
}

pub(super) fn installed_tag() -> Option<String> {
    let number = build();
    (number > 0).then(|| match Channel::installed() {
        Channel::Stable => format!("v{VERSION}-build.{number}"),
        Channel::Beta => concat!("v", env!("GT_DISPLAY_VERSION")).to_owned(),
    })
}
