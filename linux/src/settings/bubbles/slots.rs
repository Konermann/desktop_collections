//! Where bubbles start before they push each other into their final places.
use super::geometry::{Point, Size};

/// Several arrangements to start with, because none is the best one for every number of bubbles and
/// every area. All of them go from left to right, but bubbles that share apps are neighbors. `groups`
/// are bubbles that share apps.
pub fn starts(count: usize, groups: &[&[usize]], size: Size) -> Vec<Vec<Point>> {
    if count == 0 {
        return vec![Vec::new()];
    }
    let numbers = [2, 1, 3].into_iter();
    let in_rows = numbers
        .filter(|&number| number == 1 || number < count)
        .map(|number| rows(number, count, size));
    in_rows
        .chain([wave(count, size)])
        .map(|places| assigned(places, groups))
        .collect()
}

/// Gives neighboring places to bubbles that share apps.
fn assigned(places: Vec<Point>, groups: &[&[usize]]) -> Vec<Point> {
    let count = places.len();
    if count <= 2 || groups.is_empty() {
        return places;
    }
    let unit = places[0].distance(places[1]);
    let cost = |order: &[usize]| {
        // The first ones matter most, because everybody starts to read there.
        let order_cost = order
            .iter()
            .enumerate()
            .map(|(index, place)| 0.16 * place.abs_diff(index) as f64 / (index + 1) as f64);
        order_cost.sum::<f64>() + distance_of_groups(order, &places, groups, unit)
    };
    let best = improved(count, cost);
    let mirrored = mirrored(&best, &places);
    let order = match mirrored {
        Some(mirrored) if cost(&mirrored) < cost(&best) => mirrored,
        _ => best,
    };
    order.into_iter().map(|place| places[place]).collect()
}

/// Exchanges as few bubbles as possible so that those that share apps are neighbors.
pub fn exchanged(places: &[Point], groups: &[&[usize]], size: Size) -> Vec<Point> {
    let count = places.len();
    let unit = (size.width * size.height / count.max(1) as f64).sqrt();
    let order = improved(count, |order| {
        let moved = order.iter().enumerate();
        let moved = moved.filter(|(index, place)| *index != **place).count();
        0.4 * moved as f64 + distance_of_groups(order, places, groups, unit)
    });
    order.into_iter().map(|place| places[place]).collect()
}

/// How far bubbles are away from each other that share apps.
fn distance_of_groups(order: &[usize], places: &[Point], groups: &[&[usize]], unit: f64) -> f64 {
    let mut sum = 0.0;
    for group in groups {
        for (position, &first) in group.iter().enumerate() {
            for &second in &group[position + 1..] {
                let (first, second) = (places[order[first]], places[order[second]]);
                // Next to each other is better than below each other, because there is more room to
                // the sides.
                let x = (first.x - second.x) / unit;
                let y = (first.y - second.y) / unit * 1.7;
                sum += x * x + y * y;
            }
        }
    }
    sum
}

/// Exchanges the two that help most, until no exchange helps any more.
fn improved(count: usize, cost: impl Fn(&[usize]) -> f64) -> Vec<usize> {
    let mut best: Vec<usize> = (0..count).collect();
    let mut best_cost = cost(&best);
    loop {
        let mut better = None;
        for first in 0..count {
            for second in first + 1..count {
                let mut order = best.clone();
                order.swap(first, second);
                let new_cost = cost(&order);
                if new_cost < best_cost - 1e-9 {
                    best_cost = new_cost;
                    better = Some(order);
                }
            }
        }
        match better {
            Some(better) => best = better,
            None => return best,
        }
    }
}

/// The same arrangement seen in a mirror, which exchanging two at a time does not find. Nothing if the
/// places do not look the same in a mirror.
fn mirrored(order: &[usize], places: &[Point]) -> Option<Vec<usize>> {
    let left = places
        .iter()
        .map(|place| place.x)
        .fold(f64::INFINITY, f64::min);
    let right = places
        .iter()
        .map(|place| place.x)
        .fold(f64::NEG_INFINITY, f64::max);
    let mirrored = order.iter().map(|&place| {
        let wanted = Point::new(left + right - places[place].x, places[place].y);
        let found = places.iter().position(|place| place.distance(wanted) < 1.0);
        found.unwrap_or(place)
    });
    let mirrored: Vec<usize> = mirrored.collect();
    let is_complete = (0..places.len()).all(|place| mirrored.contains(&place));
    is_complete.then_some(mirrored)
}

/// A new bubble starts where most space is.
pub fn filled(places: &[Option<Point>], slots: &[Point]) -> Vec<Point> {
    let mut known: Vec<Point> = places.iter().copied().flatten().collect();
    let widest = |known: &[Point]| {
        let space = |slot: Point| {
            let distances = known.iter().map(|place| place.distance(slot));
            distances.reduce(f64::min).unwrap_or(0.0)
        };
        let mut slots = slots.iter().copied();
        let first = slots.next().unwrap_or_default();
        slots.fold(first, |widest, slot| {
            if space(slot) > space(widest) {
                slot
            } else {
                widest
            }
        })
    };
    let place = |place: &Option<Point>| {
        place.unwrap_or_else(|| {
            let widest = widest(&known);
            known.push(widest);
            widest
        })
    };
    places.iter().map(place).collect()
}

fn rows(rows: usize, count: usize, size: Size) -> Vec<Point> {
    let width = size.width / count.div_ceil(rows) as f64;
    let mut places = Vec::new();
    for row in 0..rows {
        let in_row = (count - places.len()).div_ceil(rows - row);
        for column in 0..in_row {
            let middle = (in_row as f64 - 1.0) / 2.0;
            places.push(Point::new(
                size.width / 2.0 + (column as f64 - middle) * width,
                size.height * (row as f64 + 0.5) / rows as f64,
            ));
        }
    }
    places
}

/// One row that goes up and down, which leaves room for larger bubbles.
fn wave(count: usize, size: Size) -> Vec<Point> {
    let place = |index: usize| {
        let height = if index.is_multiple_of(2) { 0.28 } else { 0.72 };
        Point::new(
            size.width * (index as f64 + 0.5) / count as f64,
            size.height * height,
        )
    };
    (0..count).map(place).collect()
}
