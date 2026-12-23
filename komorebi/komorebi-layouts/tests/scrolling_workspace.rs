use komorebi_layouts::{OperationDirection, Sizing, scrolling::resize};
use komorebi_scrolling::{ColumnWidth, Options, ScrollingSpace, Viewport};

fn strip(width: i32, columns: usize) -> ScrollingSpace<String> {
    ScrollingSpace::new(
        Options {
            default_width: ColumnWidth::Proportion(1. / columns as f64),
            ..Default::default()
        },
        Viewport {
            width,
            height: 1000,
        },
    )
}

#[test]
fn alignment_before_during_and_after_overflow() {
    let mut checks = 0;
    for width in [1200, 1365, 1537, 1920, 2528, 3840] {
        for columns in 1..=8 {
            for align in [0., 0.5, 1.] {
                for prepend in [false, true] {
                    let mut s = strip(width, columns);
                    let mut ids = Vec::new();
                    for n in 1..=columns + 2 {
                        let id = n.to_string();
                        ids.insert(if prepend { 0 } else { ids.len() }, id.clone());
                        s.reconcile(&ids, Some(&id));
                        s.align_if_fits(align);
                        let places = s.layout();
                        let active = places.iter().find(|p| p.active).unwrap().rect;
                        assert!(active.x >= 0 && active.x + active.width <= width);
                        assert!(
                            places
                                .windows(2)
                                .all(|p| p[0].rect.x + p[0].rect.width == p[1].rect.x)
                        );
                        if n <= columns {
                            let x = width as f64 * (1. - n as f64 / columns as f64) * align;
                            assert!((places[0].rect.x as f64 - x).abs() <= 1.);
                        }
                        checks += 1;
                    }
                    while ids.len() > 1 {
                        ids.remove(if prepend { 0 } else { ids.len() - 1 });
                        s.reconcile(&ids, ids.last());
                        s.align_if_fits(align);
                        if ids.len() <= columns {
                            let x = width as f64 * (1. - ids.len() as f64 / columns as f64) * align;
                            assert!((s.layout()[0].rect.x as f64 - x).abs() <= 1.);
                        }
                    }
                }
            }
        }
    }
    assert_eq!(checks, 1872);
}

#[test]
fn manual_commands_survive_passive_relayout() {
    let mut s = strip(1200, 3);
    let ids = ["A".to_owned()];
    s.reconcile(&ids, ids.first());
    s.align_if_fits(0.);
    resize(
        &mut s,
        &ids[0],
        OperationDirection::Left,
        Sizing::Decrease,
        200,
    );
    s.reconcile(&ids, ids.first());
    s.align_if_fits(0.);
    let r = s.layout()[0].rect;
    assert_eq!((r.x, r.width), (100, 300));
    s.center_column();
    for _ in 0..5 {
        s.reconcile(&ids, ids.first());
        s.align_if_fits(0.);
        assert_eq!(s.layout()[0].rect.x, 450);
    }
    s.align_if_fits(1.);
    assert_eq!(s.layout()[0].rect.x, 900);
}
