//! cargo run --example show lesson.pptx
fn main() {
    let path = std::env::args().nth(1).expect("which .pptx?");
    pptxed::show(path).unwrap();
}
