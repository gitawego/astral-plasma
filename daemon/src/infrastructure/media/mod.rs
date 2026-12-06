pub mod art_cache;
pub mod generic_adapter;
pub mod native_adapter;
pub mod netease_adapter;
pub mod qqmusic_adapter;
pub mod registry;
pub mod spotify_adapter;
pub mod universal_cover;

pub use art_cache::ArtCache;
pub use generic_adapter::GenericWineAdapter;
pub use native_adapter::NativeMprisAdapter;
pub use netease_adapter::NetEaseAdapter;
pub use qqmusic_adapter::QQMusicAdapter;
pub use registry::WinePlayerRegistry;
pub use spotify_adapter::SpotifyWineAdapter;
pub use universal_cover::UniversalCoverResolver;
