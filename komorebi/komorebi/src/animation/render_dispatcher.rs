use color_eyre::eyre;

pub trait RenderDispatcher {
    fn get_animation_key(&self) -> String;
    /// Only identical translations of tiled windows can share a request.
    fn horizontal_target(&self) -> Option<crate::core::Rect> {
        None
    }
    fn pre_render(&self) -> eyre::Result<()>;
    fn render(&self, delta: f64) -> eyre::Result<()>;
    fn post_render(&self) -> eyre::Result<()>;

    /// Called only after the previous owner finished restoring the window.
    /// Return false if there is no visible movement to animate.
    fn refresh_start(&mut self) -> bool {
        true
    }

    /// Called after cleanup and release of this animation's key.
    fn released(&self) {}

    /// Called by the animation engine when an in-flight animation is cancelled
    /// before it could complete. Implementors should use this to release any
    /// resources allocated in `pre_render` and bring the underlying window
    /// back to a consistent visible state. Default: no-op.
    fn cleanup_on_cancel(&self) {}

    /// Whether the frames of this animation are only seen once the compositor
    /// has presented them, so that the engine should wait for it after drawing
    /// them rather than only for the time a frame is meant to take. Default: false.
    fn paces_with_compositor(&self) -> bool {
        false
    }
}
