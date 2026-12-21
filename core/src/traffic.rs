use serde_json::{Value, json};
use std::collections::BTreeMap;

#[derive(Default)]
pub struct History {
    last: [u64; 2],
    hours: BTreeMap<u64, [u64; 2]>,
}

impl History {
    pub fn sample(&mut self, hour: u64, total: [u64; 2]) {
        self.hours.retain(|&key, _| key <= hour && hour - key < 24);
        let bucket = self.hours.entry(hour).or_default();
        for (i, value) in total.into_iter().enumerate() {
            let change = value.checked_sub(self.last[i]).unwrap_or(value);
            bucket[i] = bucket[i].saturating_add(change);
        }
        self.last = total;
    }

    pub fn reset_counter(&mut self) {
        self.last = [0, 0];
    }

    pub fn rows(&self, hour: u64) -> Value {
        Value::Array(self.hours.iter().rev()
            .filter(|&(&time, _)| time <= hour && hour - time < 24)
            .map(|(&time, &[up, down])| json!({"hour":time,"up":up,"down":down}))
            .collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn aggregate_without_double_counting_across_reload() {
        let mut history = History::default();
        history.sample(2, [10, 20]);
        history.sample(2, [20, 40]);
        history.sample(3, [21, 46]);
        history.reset_counter();
        history.sample(3, [10, 20]);
        assert_eq!(history.rows(3), json!([
            {"hour":3,"up":11,"down":26},{"hour":2,"up":20,"down":40}
        ]));
        assert_eq!(history.rows(26).as_array().unwrap().len(), 1);
        assert_eq!(history.rows(27), json!([]));
    }
}
