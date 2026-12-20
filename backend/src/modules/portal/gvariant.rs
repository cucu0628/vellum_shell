//! A GVariant szoveges alakja (`g_variant_print`, tipusjelolessel), D-Bus
//! ertekke alakitva. A `gsettings list-recursively` kimenetet olvassuk vele.
//!
//! A kiiras minden nem egyertelmu erteket jelol (`uint32 0`, `@as []`), igy a
//! tipus kikovetkeztetheto: a jeloletlen egesz `int32`, a tizedesponttal irt
//! szam `double`, egy tomb vagy szotar tobbi eleme az elso tipusat koveti. A
//! D-Busban nem letezo `maybe` tipusu ertekre `None` a valasz.

use zbus::zvariant::{Array, Dict, ObjectPath, OwnedValue, Signature, StructureBuilder, Value};

pub(super) fn parse(text: &str) -> Option<OwnedValue> {
    let mut parser = Parser { text: text.as_bytes(), pos: 0 };
    let value = parser.value(None)?;
    parser.skip_ws();
    if parser.pos != parser.text.len() {
        return None;
    }
    OwnedValue::try_from(value).ok()
}

struct Parser<'t> {
    text: &'t [u8],
    pos: usize,
}

impl Parser<'_> {
    fn peek(&self) -> Option<u8> {
        self.text.get(self.pos).copied()
    }

    fn skip_ws(&mut self) {
        while self.peek().is_some_and(|byte| byte.is_ascii_whitespace()) {
            self.pos += 1;
        }
    }

    fn eat(&mut self, byte: u8) -> bool {
        self.skip_ws();
        if self.peek() == Some(byte) {
            self.pos += 1;
            true
        } else {
            false
        }
    }

    /// Kulcsszo vagy szam: a kovetkezo elvalasztoig.
    fn token(&mut self) -> &str {
        let start = self.pos;
        while let Some(byte) = self.peek() {
            if byte.is_ascii_whitespace() || b",)]}>:".contains(&byte) {
                break;
            }
            self.pos += 1;
        }
        std::str::from_utf8(&self.text[start..self.pos]).unwrap_or("")
    }

    fn value(&mut self, expected: Option<&Signature>) -> Option<Value<'static>> {
        self.skip_ws();
        match self.peek()? {
            b'@' => {
                self.pos += 1;
                // A tipus zarojeleket is tartalmazhat: csak a szokoz zarja.
                let start = self.pos;
                while self.peek().is_some_and(|byte| !byte.is_ascii_whitespace()) {
                    self.pos += 1;
                }
                let text = std::str::from_utf8(&self.text[start..self.pos]).ok()?;
                let signature = Signature::try_from(text).ok()?;
                if expected.is_some_and(|expected| *expected != signature) {
                    return None;
                }
                self.value(Some(&signature))
            }
            b'\'' | b'"' => {
                let text = self.string()?;
                typed_string(text, expected)
            }
            b'b' if matches!(self.text.get(self.pos + 1), Some(b'\'' | b'"')) => {
                self.pos += 1;
                let bytes = self.string()?.into_bytes();
                match expected {
                    None | Some(Signature::Array(_)) => Some(Value::from(bytes)),
                    Some(_) => None,
                }
            }
            b'[' => self.array(expected),
            b'(' => self.tuple(expected),
            b'{' => self.dict(expected),
            b'<' => {
                self.pos += 1;
                let inner = self.value(None)?;
                if !self.eat(b'>') {
                    return None;
                }
                match expected {
                    None | Some(Signature::Variant) => Some(Value::Value(Box::new(inner))),
                    Some(_) => None,
                }
            }
            _ => {
                let token = self.token().to_string();
                if let Some(signature) = keyword_type(&token) {
                    if expected.is_some_and(|expected| *expected != signature) {
                        return None;
                    }
                    return self.value(Some(&signature));
                }
                match token.as_str() {
                    "true" | "false" => match expected {
                        None | Some(Signature::Bool) => Some(Value::Bool(token == "true")),
                        Some(_) => None,
                    },
                    "objectpath" | "signature" => {
                        self.skip_ws();
                        let text = self.string()?;
                        let signature = if token == "objectpath" {
                            Signature::ObjectPath
                        } else {
                            Signature::Signature
                        };
                        typed_string(text, Some(&signature))
                    }
                    _ => number(&token, expected),
                }
            }
        }
    }

    fn string(&mut self) -> Option<String> {
        let quote = self.peek()?;
        self.pos += 1;
        let mut out = Vec::new();
        loop {
            let byte = self.peek()?;
            self.pos += 1;
            if byte == quote {
                break;
            }
            if byte != b'\\' {
                out.push(byte);
                continue;
            }
            let escaped = self.peek()?;
            self.pos += 1;
            match escaped {
                b'n' => out.push(b'\n'),
                b't' => out.push(b'\t'),
                b'r' => out.push(b'\r'),
                b'a' => out.push(0x07),
                b'b' => out.push(0x08),
                b'f' => out.push(0x0c),
                b'v' => out.push(0x0b),
                b'u' | b'U' => {
                    let len = if escaped == b'u' { 4 } else { 8 };
                    let digits = self.text.get(self.pos..self.pos + len)?;
                    let code = u32::from_str_radix(std::str::from_utf8(digits).ok()?, 16).ok()?;
                    self.pos += len;
                    let mut buffer = [0u8; 4];
                    out.extend_from_slice(
                        char::from_u32(code)?.encode_utf8(&mut buffer).as_bytes(),
                    );
                }
                other => out.push(other),
            }
        }
        String::from_utf8(out).ok()
    }

    fn array(&mut self, expected: Option<&Signature>) -> Option<Value<'static>> {
        self.pos += 1;
        let mut element = match expected {
            Some(Signature::Array(child)) => Some(Signature::clone(child)),
            Some(_) => return None,
            None => None,
        };
        let mut items = Vec::new();
        loop {
            if self.eat(b']') {
                break;
            }
            if !items.is_empty() && !self.eat(b',') {
                return None;
            }
            let item = self.value(element.as_ref())?;
            if element.is_none() {
                element = Some(item.value_signature().clone());
            }
            items.push(item);
        }
        let mut array = Array::new(&element?);
        for item in items {
            array.append(item).ok()?;
        }
        Some(Value::Array(array))
    }

    fn tuple(&mut self, expected: Option<&Signature>) -> Option<Value<'static>> {
        self.pos += 1;
        let fields: Option<Vec<Signature>> = match expected {
            Some(Signature::Structure(fields)) => Some(fields.iter().cloned().collect()),
            Some(_) => return None,
            None => None,
        };
        let mut values = Vec::new();
        loop {
            if self.eat(b')') {
                break;
            }
            if !values.is_empty() {
                if !self.eat(b',') {
                    return None;
                }
                // Egyelemu tuple: `(1,)`.
                if self.eat(b')') {
                    break;
                }
            }
            let signature = fields.as_ref().and_then(|fields| fields.get(values.len()));
            if fields.is_some() && signature.is_none() {
                return None;
            }
            values.push(self.value(signature)?);
        }
        if values.is_empty() || fields.is_some_and(|fields| fields.len() != values.len()) {
            return None;
        }
        let structure = values
            .into_iter()
            .fold(StructureBuilder::new(), |builder, value| builder.append_field(value))
            .build()
            .ok()?;
        Some(Value::Structure(structure))
    }

    fn dict(&mut self, expected: Option<&Signature>) -> Option<Value<'static>> {
        self.pos += 1;
        let (mut key_type, mut value_type) = match expected {
            Some(Signature::Dict { key, value }) => {
                (Some(Signature::clone(key)), Some(Signature::clone(value)))
            }
            Some(_) => return None,
            None => (None, None),
        };
        let mut entries = Vec::new();
        loop {
            if self.eat(b'}') {
                break;
            }
            if !entries.is_empty() && !self.eat(b',') {
                return None;
            }
            let key = self.value(key_type.as_ref())?;
            if !self.eat(b':') {
                return None;
            }
            let value = self.value(value_type.as_ref())?;
            key_type.get_or_insert_with(|| key.value_signature().clone());
            value_type.get_or_insert_with(|| value.value_signature().clone());
            entries.push((key, value));
        }
        let mut dict = Dict::new(&key_type?, &value_type?);
        for (key, value) in entries {
            dict.append(key, value).ok()?;
        }
        Some(Value::Dict(dict))
    }
}

fn keyword_type(token: &str) -> Option<Signature> {
    Some(match token {
        "byte" => Signature::U8,
        "int16" => Signature::I16,
        "uint16" => Signature::U16,
        "int32" => Signature::I32,
        "uint32" => Signature::U32,
        "int64" => Signature::I64,
        "uint64" => Signature::U64,
        "double" => Signature::F64,
        _ => return None,
    })
}

fn typed_string(text: String, expected: Option<&Signature>) -> Option<Value<'static>> {
    match expected {
        None | Some(Signature::Str) => Some(Value::from(text)),
        Some(Signature::ObjectPath) => Some(Value::ObjectPath(ObjectPath::try_from(text).ok()?)),
        Some(Signature::Signature) => {
            Some(Value::Signature(Signature::try_from(text.as_str()).ok()?))
        }
        Some(_) => None,
    }
}

fn integer(token: &str) -> Option<i128> {
    let (negative, digits) = match token.strip_prefix('-') {
        Some(rest) => (true, rest),
        None => (false, token.strip_prefix('+').unwrap_or(token)),
    };
    let value = match digits.strip_prefix("0x").or_else(|| digits.strip_prefix("0X")) {
        Some(hex) => i128::from_str_radix(hex, 16).ok()?,
        None => digits.parse::<i128>().ok()?,
    };
    Some(if negative { -value } else { value })
}

fn number(token: &str, expected: Option<&Signature>) -> Option<Value<'static>> {
    let float = || token.parse::<f64>().ok().map(Value::F64);
    match expected {
        None => {
            let decimal = !token.starts_with("0x")
                && (token.contains(['.', 'e', 'E']) || token.contains("inf") || token == "nan");
            if decimal { float() } else { Some(Value::I32(i32::try_from(integer(token)?).ok()?)) }
        }
        Some(Signature::F64) => float(),
        Some(Signature::U8) => Some(Value::U8(u8::try_from(integer(token)?).ok()?)),
        Some(Signature::I16) => Some(Value::I16(i16::try_from(integer(token)?).ok()?)),
        Some(Signature::U16) => Some(Value::U16(u16::try_from(integer(token)?).ok()?)),
        Some(Signature::I32) => Some(Value::I32(i32::try_from(integer(token)?).ok()?)),
        Some(Signature::U32) => Some(Value::U32(u32::try_from(integer(token)?).ok()?)),
        Some(Signature::I64) => Some(Value::I64(i64::try_from(integer(token)?).ok()?)),
        Some(Signature::U64) => Some(Value::U64(u64::try_from(integer(token)?).ok()?)),
        Some(_) => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn signature_of(text: &str) -> String {
        parse(text).unwrap().value_signature().to_string()
    }

    #[test]
    fn scalars_keep_their_printed_types() {
        assert_eq!(
            parse("'Adwaita'").unwrap(),
            OwnedValue::from(zbus::zvariant::Str::from("Adwaita"))
        );
        assert_eq!(parse("true").unwrap(), OwnedValue::from(true));
        assert_eq!(parse("uint32 30").unwrap(), OwnedValue::from(30u32));
        assert_eq!(parse("-1").unwrap(), OwnedValue::from(-1i32));
        assert_eq!(parse("1.0").unwrap(), OwnedValue::from(1.0f64));
        assert_eq!(parse("byte 0x1f").unwrap(), OwnedValue::from(31u8));
        assert_eq!(parse("int64 -5").unwrap(), OwnedValue::from(-5i64));
        assert_eq!(signature_of("objectpath '/org/x'"), "o");
    }

    #[test]
    fn strings_unescape() {
        let value: String = parse(r#""it's \"x\"\n\u00e9""#).unwrap().try_into().unwrap();
        assert_eq!(value, "it's \"x\"\né");
    }

    #[test]
    fn containers_take_their_types_from_annotations_and_first_items() {
        assert_eq!(signature_of("@as []"), "as");
        assert_eq!(signature_of("@a(ss) []"), "a(ss)");
        assert_eq!(signature_of("['a', 'b']"), "as");
        assert_eq!(signature_of("[('xkb', 'us'), ('xkb', 'hu')]"), "a(ss)");
        assert_eq!(signature_of("[uint32 1, 2]"), "au");
        assert_eq!(signature_of("(0.0, 0.0)"), "(dd)");
        assert_eq!(
            signature_of("{'pointer-step': <1.0>, 'pointer-speeds': <[0.0, 1.0]>}"),
            "a{sv}"
        );
        assert_eq!(signature_of("('single',)"), "(s)");
        let items: Vec<u32> = parse("[uint32 1, 2]").unwrap().try_into().unwrap();
        assert_eq!(items, vec![1, 2]);
    }

    #[test]
    fn unsupported_or_broken_text_is_rejected() {
        assert!(parse("@ms nothing").is_none());
        assert!(parse("[]").is_none());
        assert!(parse("'open").is_none());
        assert!(parse("[1, 'a']").is_none());
        assert!(parse("1 2").is_none());
        assert!(parse("uint32 -1").is_none());
    }
}
