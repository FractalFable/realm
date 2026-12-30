//! The rules of Corsair in Rust.
//!
//! `packages/corsair_core` in Dart says what is right, and stays the engine in
//! use. This crate has to reach the same state after every step of a match.
//! `PARITY.md` says what that means and how it is checked.

pub mod ability;
pub mod action;
pub mod bot;
pub mod deck;
#[cfg(feature = "ffi")]
pub mod ffi;
pub mod planner;
pub mod cards;
pub mod catalog;
pub mod coverage;
pub mod engine;
pub mod filter;
pub mod ids;
pub mod json;
pub mod match_rules;
pub mod rng;
pub mod rules;
pub mod state;
pub mod steps;
