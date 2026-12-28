//! Where apps and the ways between them are in the round picture. Apps of the same collection stand next
//! to each other.
use super::summary::Way;
use crate::activity::{Key, Place};
use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap};
use std::f64::consts::TAU;

const MAXIMUM_APPS: usize = 14;
const MAXIMUM_LINES: usize = 40;
/// Between two collections, compared with the space of an app.
const GAP: f64 = 0.6;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Node {
    pub place: Place,
    /// Clockwise from the top, in radians.
    pub angle: f64,
}

/// From one node to another one.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Line {
    pub start: usize,
    pub end: usize,
    pub count: u32,
}

/// A collection at the outside.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Arc {
    pub collection: Option<Key>,
    pub start: f64,
    pub end: f64,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Ring {
    pub nodes: Vec<Node>,
    /// The most used one first.
    pub lines: Vec<Line>,
    pub arcs: Vec<Arc>,
}

impl Ring {
    /// The collections are in the order of the settings. Apps of other ones come last.
    pub fn new(ways: &[Way], collections: &[Key]) -> Self {
        let mut counts: HashMap<Place, u32> = HashMap::new();
        for way in ways {
            for place in way.places {
                *counts.entry(place).or_default() += way.count;
            }
        }
        let mut places: Vec<(Place, u32)> = counts.into_iter().collect();
        places.sort_by_key(|(place, count)| (Reverse(*count), *place));
        places.truncate(MAXIMUM_APPS);
        let mut groups: BTreeMap<usize, Vec<Place>> = BTreeMap::new();
        for (place, _) in &places {
            let known = |key: Key| collections.iter().position(|other| *other == key);
            let group = place.collection.and_then(known);
            groups
                .entry(group.unwrap_or(collections.len()))
                .or_default()
                .push(*place);
        }

        let mut ring = Self::default();
        let gap = if groups.len() > 1 { GAP } else { 0.0 };
        let step = TAU / (places.len() as f64 + groups.len() as f64 * gap).max(1.0);
        let mut angle = step * gap / 2.0;
        for (group, places) in groups {
            ring.arcs.push(Arc {
                collection: collections.get(group).copied(),
                start: angle,
                end: angle + step * places.len() as f64,
            });
            for place in places {
                let angle_of_app = angle + step / 2.0;
                ring.nodes.push(Node {
                    place,
                    angle: angle_of_app,
                });
                angle += step;
            }
            angle += step * gap;
        }

        let position = |place: Place| ring.nodes.iter().position(|node| node.place == place);
        let lines = ways.iter().filter_map(|way| {
            let [first, second] = way.places.map(position);
            let (first, second) = (first?, second?);
            Some(Line {
                start: first.min(second),
                end: first.max(second),
                count: way.count,
            })
        });
        let mut lines: Vec<Line> = lines.collect();
        lines.sort_by_key(|line| (Reverse(line.count), line.start, line.end));
        lines.truncate(MAXIMUM_LINES);
        ring.lines = lines;
        ring
    }

    /// The other ends of all lines from here, the most used one first.
    pub fn neighbors(&self, node: usize) -> impl Iterator<Item = (usize, u32)> {
        self.lines.iter().filter_map(move |line| match node {
            _ if line.start == node => Some((line.end, line.count)),
            _ if line.end == node => Some((line.start, line.count)),
            _ => None,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const STUDY: Key = Key(1);
    const WORK: Key = Key(2);

    fn place(app: u64, collection: Key) -> Place {
        Place {
            app: Key(app),
            collection: Some(collection),
        }
    }

    fn way(first: Place, second: Place, count: u32) -> Way {
        Way {
            places: [first, second],
            count,
        }
    }

    #[test]
    fn the_ring_keeps_collections_together() {
        let (editor, browser) = (place(10, STUDY), place(11, STUDY));
        let (mail, old) = (place(12, WORK), place(13, Key(3)));
        let ways = [
            way(editor, browser, 5),
            way(browser, mail, 2),
            way(mail, old, 1),
        ];
        let ring = Ring::new(&ways, &[STUDY, WORK]);
        let places: Vec<Place> = ring.nodes.iter().map(|node| node.place).collect();
        assert_eq!(places, [browser, editor, mail, old]);
        let arcs: Vec<_> = ring.arcs.iter().map(|arc| arc.collection).collect();
        assert_eq!(arcs, [Some(STUDY), Some(WORK), None]);
        for (node, arc) in ring.nodes.iter().zip([0, 0, 1, 2]) {
            assert!((ring.arcs[arc].start..ring.arcs[arc].end).contains(&node.angle));
        }
        assert!(ring.arcs[2].end < TAU);
        assert!(ring.neighbors(0).eq([(1, 5), (2, 2)]));
    }

    #[test]
    fn the_ring_leaves_out_rare_apps() {
        let hub = place(99, STUDY);
        let ways: Vec<Way> = (0..30)
            .map(|app| way(place(app, STUDY), hub, 30 - app as u32))
            .collect();
        let ring = Ring::new(&ways, &[STUDY]);
        assert_eq!(ring.nodes.len(), MAXIMUM_APPS);
        assert_eq!(ring.lines.len(), MAXIMUM_APPS - 1);
        assert_eq!(Ring::new(&[], &[STUDY]), Ring::default());
    }
}
