pragma Singleton
import QtQuick
import Astral.Kernel.Host 1.0

// Pure-Qt Theme shim for `Astral.Kernel` components. It reads the store the shell
// fills from the real Theme; before that every token is undefined, which keeps the
// existing per-call-site fallbacks working in the offscreen harness.
QtObject {
    readonly property var source: KernelTokens.theme
    readonly property var archetypeLiquidGlass: source ? source.archetypeLiquidGlass : undefined
    readonly property var archetypeNordicMinimal: source ? source.archetypeNordicMinimal : undefined
    readonly property var archetypeCyberpunkNeon: source ? source.archetypeCyberpunkNeon : undefined
    readonly property var archetypes: source ? source.archetypes : undefined
    readonly property var archetypeName: source ? source.archetypeName : undefined
    readonly property var activeArchetype: source ? source.activeArchetype : undefined
    readonly property var material: source ? source.material : undefined
    readonly property var surfaceStyle: source ? source.surfaceStyle : undefined
    readonly property var specularEnabled: source ? source.specularEnabled : undefined
    readonly property var causticEnabled: source ? source.causticEnabled : undefined
    readonly property var shadowsEnabled: source ? source.shadowsEnabled : undefined
    readonly property var innerRimEnabled: source ? source.innerRimEnabled : undefined
    readonly property var specularWidth: source ? source.specularWidth : undefined
    readonly property var borderWidth: source ? source.borderWidth : undefined
    readonly property var causticIntensity: source ? source.causticIntensity : undefined
    readonly property var shadowElevationScale: source ? source.shadowElevationScale : undefined
    readonly property var userCornerRadius: source ? source.userCornerRadius : undefined
    readonly property var cornerRadiusScale: source ? source.cornerRadiusScale : undefined
    readonly property var blurStrength: source ? source.blurStrength : undefined
    readonly property var blurStrengthScale: source ? source.blurStrengthScale : undefined
    readonly property var filletRounding: source ? source.filletRounding : undefined
    readonly property var radiusFull: source ? source.radiusFull : undefined
    readonly property var radiusLarge: source ? source.radiusLarge : undefined
    readonly property var radiusMedium: source ? source.radiusMedium : undefined
    readonly property var radiusSmall: source ? source.radiusSmall : undefined
    readonly property var radiusExtraSmall: source ? source.radiusExtraSmall : undefined
    readonly property var spaceExtraLarge: source ? source.spaceExtraLarge : undefined
    readonly property var spaceLarge: source ? source.spaceLarge : undefined
    readonly property var spaceMedium: source ? source.spaceMedium : undefined
    readonly property var spaceSmall: source ? source.spaceSmall : undefined
    readonly property var spaceExtraSmall: source ? source.spaceExtraSmall : undefined
    readonly property var padExtraLarge: source ? source.padExtraLarge : undefined
    readonly property var padLarge: source ? source.padLarge : undefined
    readonly property var padMedium: source ? source.padMedium : undefined
    readonly property var padSmall: source ? source.padSmall : undefined
    readonly property var padExtraSmall: source ? source.padExtraSmall : undefined
    readonly property var fontFamily: source ? source.fontFamily : undefined
    readonly property var fontMonospace: source ? source.fontMonospace : undefined
    readonly property var fontTitleLarge: source ? source.fontTitleLarge : undefined
    readonly property var fontTitleMedium: source ? source.fontTitleMedium : undefined
    readonly property var fontTitleSmall: source ? source.fontTitleSmall : undefined
    readonly property var fontBodyMedium: source ? source.fontBodyMedium : undefined
    readonly property var fontBodySmall: source ? source.fontBodySmall : undefined
    readonly property var fontLabelSmall: source ? source.fontLabelSmall : undefined
    readonly property var fontSmall: source ? source.fontSmall : undefined
    readonly property var fontMedium: source ? source.fontMedium : undefined
    readonly property var fontLarge: source ? source.fontLarge : undefined
    readonly property var animDurationFast: source ? source.animDurationFast : undefined
    readonly property var animDurationNormal: source ? source.animDurationNormal : undefined
    readonly property var animDurationSlow: source ? source.animDurationSlow : undefined
    readonly property var animEasing: source ? source.animEasing : undefined
    readonly property var decorativeMaxFps: source ? source.decorativeMaxFps : undefined
    readonly property var mediaArtPreviewEdge: source ? source.mediaArtPreviewEdge : undefined
    readonly property var animExpressiveFastSpatial: source ? source.animExpressiveFastSpatial : undefined
    readonly property var animExpressiveDefaultSpatial: source ? source.animExpressiveDefaultSpatial : undefined
    readonly property var animExpressiveSlowSpatial: source ? source.animExpressiveSlowSpatial : undefined
    readonly property var animExpressiveFastEffects: source ? source.animExpressiveFastEffects : undefined
    readonly property var animExpressiveDefaultEffects: source ? source.animExpressiveDefaultEffects : undefined
    readonly property var animExpressiveSlowEffects: source ? source.animExpressiveSlowEffects : undefined
    readonly property var animEmphasized: source ? source.animEmphasized : undefined
    readonly property var curveExpressiveDefaultSpatial: source ? source.curveExpressiveDefaultSpatial : undefined
    readonly property var curveExpressiveFastSpatial: source ? source.curveExpressiveFastSpatial : undefined
    readonly property var curveExpressiveSlowSpatial: source ? source.curveExpressiveSlowSpatial : undefined
    readonly property var curveExpressiveFastEffects: source ? source.curveExpressiveFastEffects : undefined
    readonly property var curveExpressiveDefaultEffects: source ? source.curveExpressiveDefaultEffects : undefined
    readonly property var curveExpressiveSlowEffects: source ? source.curveExpressiveSlowEffects : undefined
    readonly property var curveEmphasizedDecel: source ? source.curveEmphasizedDecel : undefined
    readonly property var curveStandard: source ? source.curveStandard : undefined
    readonly property var shadowColor: source ? source.shadowColor : undefined
    readonly property var borderSubtle: source ? source.borderSubtle : undefined
    readonly property var radiusGlassModal: source ? source.radiusGlassModal : undefined
    readonly property var radiusGlassCard: source ? source.radiusGlassCard : undefined
    readonly property var radiusGlassItem: source ? source.radiusGlassItem : undefined
    readonly property var radiusGlassPill: source ? source.radiusGlassPill : undefined
    readonly property var glassSpecularWidth: source ? source.glassSpecularWidth : undefined
    readonly property var glassBorderWidth: source ? source.glassBorderWidth : undefined
    readonly property var glassCausticIntensity: source ? source.glassCausticIntensity : undefined
    readonly property var glassScaleBounce: source ? source.glassScaleBounce : undefined
    readonly property var animGlassPress: source ? source.animGlassPress : undefined
    readonly property var animGlassRelease: source ? source.animGlassRelease : undefined
    readonly property var curveGlassElastic: source ? source.curveGlassElastic : undefined
    readonly property var mediaCircularCover: source ? source.mediaCircularCover : undefined
    readonly property var mediaOrbitalRing: source ? source.mediaOrbitalRing : undefined
    readonly property var mediaVinylSpin: source ? source.mediaVinylSpin : undefined
    readonly property var mediaCoverStyle: source ? source.mediaCoverStyle : undefined
    readonly property var isCyberpunk: source ? source.isCyberpunk : undefined
    readonly property var defaultHostAvatar: source ? source.defaultHostAvatar : undefined
}
