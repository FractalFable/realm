//! Reading JSON the way `ability.dart` does. The cards come from Dart, which
//! has checked them, so a wrong type here is a bug and panics.

pub use serde_json::Value as J;
pub type Obj = serde_json::Map<String, J>;

pub fn obj(value: &J) -> &Obj {
    value.as_object().unwrap_or_else(|| panic!("expected an object: {value}"))
}

pub fn req_str<'a>(json: &'a Obj, key: &str) -> &'a str {
    opt_str(json, key).unwrap_or_else(|| panic!("expected a string at {key}"))
}

pub fn opt_str<'a>(json: &'a Obj, key: &str) -> Option<&'a str> {
    match json.get(key) {
        None | Some(J::Null) => None,
        Some(J::String(text)) => Some(text),
        Some(other) => panic!("expected a string at {key}: {other}"),
    }
}

pub fn opt_int(json: &Obj, key: &str) -> Option<i64> {
    match json.get(key) {
        None | Some(J::Null) => None,
        Some(other) => Some(other.as_i64().unwrap_or_else(|| panic!("expected an int at {key}: {other}"))),
    }
}

pub fn req_int(json: &Obj, key: &str) -> i64 {
    opt_int(json, key).unwrap_or_else(|| panic!("expected an int at {key}"))
}

pub fn req_bool(json: &Obj, key: &str) -> bool {
    match json.get(key) {
        Some(J::Bool(value)) => *value,
        _ => panic!("expected a bool at {key}"),
    }
}

pub fn opt_bool(json: &Obj, key: &str) -> bool {
    match json.get(key) {
        None | Some(J::Null) => false,
        Some(J::Bool(value)) => *value,
        Some(other) => panic!("expected a bool at {key}: {other}"),
    }
}

pub fn has(json: &Obj, key: &str) -> bool {
    !matches!(json.get(key), None | Some(J::Null))
}

pub fn opt_list<'a>(json: &'a Obj, key: &str) -> &'a [J] {
    match json.get(key) {
        None | Some(J::Null) => &[],
        Some(J::Array(list)) => list,
        Some(other) => panic!("expected a list at {key}: {other}"),
    }
}

pub fn str_list<'a>(json: &'a Obj, key: &str) -> impl Iterator<Item = &'a str> {
    let key = key.to_string();
    opt_list(json, &key.clone())
        .iter()
        .map(move |item| item.as_str().unwrap_or_else(|| panic!("expected strings at {key}")))
}

pub fn opt_obj<'a>(json: &'a Obj, key: &str) -> Option<&'a Obj> {
    match json.get(key) {
        None | Some(J::Null) => None,
        Some(other) => Some(obj(other)),
    }
}

/// An enum whose values have the names that Dart gives them, in Dart's order.
#[macro_export]
macro_rules! named {
    ($(#[$meta:meta])* $name:ident { $($variant:ident = $text:literal),+ $(,)? }) => {
        $(#[$meta])*
        #[derive(Clone, Copy, PartialEq, Eq, Hash, Debug, PartialOrd, Ord)]
        #[repr(u8)]
        pub enum $name { $($variant),+ }
        impl $name {
            pub const ALL: &'static [$name] = &[$($name::$variant),+];
            pub fn name(self) -> &'static str {
                match self { $($name::$variant => $text),+ }
            }
            pub fn find(name: &str) -> Option<$name> {
                match name { $($text => Some($name::$variant),)+ _ => None }
            }
            pub fn from_name(name: &str) -> $name {
                Self::find(name).unwrap_or_else(|| panic!("unknown {}: {name}", stringify!($name)))
            }
            pub fn opt(json: &$crate::json::Obj, key: &str) -> Option<$name> {
                $crate::json::opt_str(json, key).map(Self::from_name)
            }
            pub fn bit(self) -> u64 { 1u64 << (self as u8) }
        }
    };
}
