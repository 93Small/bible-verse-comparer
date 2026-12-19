package org.versecomparer.app.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.util.Locale
import org.versecomparer.app.composeColor
import org.versecomparer.core.RgbColor

/** A settings section whose title expands and collapses it; the state survives rotation. */
@Composable
fun SettingsSection(title: String, initiallyExpanded: Boolean = true, content: @Composable () -> Unit) {
    var expanded by rememberSaveable(title) { mutableStateOf(initiallyExpanded) }
    Column(Modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = if (expanded) "Collapse" else "Expand") { expanded = !expanded }
                .padding(vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Default.ExpandMore, contentDescription = null, Modifier.rotate(if (expanded) 0f else -90f))
            Spacer(Modifier.width(8.dp))
            Text(title, style = MaterialTheme.typography.titleSmall)
        }
        AnimatedVisibility(expanded) {
            Column(Modifier.padding(start = 8.dp, bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) { content() }
        }
        HorizontalDivider()
    }
}

/** A row with a label and a switch, the whole row toggling it. */
@Composable
fun SwitchRow(label: String, checked: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(
        modifier.fillMaxWidth().heightIn(min = 48.dp)
            .clickable(enabled = enabled, role = Role.Switch) { onChange(!checked) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.weight(1f).padding(end = 8.dp), style = MaterialTheme.typography.bodyMedium)
        Switch(checked = checked, onCheckedChange = null, enabled = enabled)
    }
}

@Composable
fun CheckboxRow(label: String, checked: Boolean, modifier: Modifier = Modifier, onChange: (Boolean) -> Unit) {
    Row(
        modifier.heightIn(min = 48.dp).clickable(role = Role.Checkbox) { onChange(!checked) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Checkbox(checked = checked, onCheckedChange = null)
        Spacer(Modifier.width(8.dp))
        Text(label, style = MaterialTheme.typography.bodyMedium)
    }
}

/** A labeled menu of choices. */
@Composable
fun <T> Dropdown(label: String?, selected: T, choices: List<T>, name: (T) -> String, modifier: Modifier = Modifier, enabled: Boolean = true, onSelect: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Column(modifier) {
        if (label != null) Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Box {
            OutlinedButton(onClick = { open = true }, enabled = enabled, modifier = Modifier.semantics { contentDescription = "${label ?: ""} ${name(selected)}" }) {
                Text(name(selected), maxLines = 1)
                Icon(Icons.Default.ArrowDropDown, contentDescription = null)
            }
            DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                for (choice in choices) {
                    DropdownMenuItem(text = { Text(name(choice)) }, onClick = { open = false; onSelect(choice) })
                }
            }
        }
    }
}

/** A segmented choice, for two to five short options. */
@Composable
fun <T> Segmented(selected: T, choices: List<T>, name: (T) -> String, modifier: Modifier = Modifier, onSelect: (T) -> Unit) {
    SingleChoiceSegmentedButtonRow(modifier) {
        choices.forEachIndexed { index, choice ->
            SegmentedButton(
                selected = choice == selected,
                onClick = { onSelect(choice) },
                shape = SegmentedButtonDefaults.itemShape(index, choices.size),
            ) { Text(name(choice), maxLines = 1) }
        }
    }
}

/** A number with − and + buttons and a field to type it, like the Mac app's steppers. */
@Composable
fun NumberStepper(label: String, value: Double, range: ClosedFloatingPointRange<Double>, unit: String = "pt", step: Double = 1.0, onChange: (Double) -> Unit) {
    var text by remember(value) { mutableStateOf(format(value)) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
        IconButton(onClick = { onChange((value - step).coerceIn(range)) }, enabled = value > range.start) {
            Icon(Icons.Default.Remove, contentDescription = "Decrease $label")
        }
        OutlinedTextField(
            value = text,
            onValueChange = { typed ->
                text = typed
                typed.toDoubleOrNull()?.let { if (it in range) onChange(it) }
            },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
            suffix = { Text(unit) },
            modifier = Modifier.width(110.dp).semantics { contentDescription = label },
        )
        IconButton(onClick = { onChange((value + step).coerceIn(range)) }, enabled = value < range.endInclusive) {
            Icon(Icons.Default.Add, contentDescription = "Increase $label")
        }
    }
}

private fun format(value: Double) = if (value == Math.floor(value)) value.toLong().toString() else value.toString()

/**
 * A slider that follows `value` when it changes elsewhere (such as a typed number). Material 3's
 * `rememberSliderState` only reads its starting value, so the state is kept in step here.
 */
@Composable
fun ValueSlider(
    value: Float, onValueChange: (Float) -> Unit, valueRange: ClosedFloatingPointRange<Float>, modifier: Modifier = Modifier,
    steps: Int = 0, enabled: Boolean = true,
) {
    val state = remember(steps, valueRange) { SliderState(value, steps, valueRange) }
    state.value = value
    Slider(state = state, onValueChange = onValueChange, modifier = modifier, enabled = enabled)
}

/** A labeled slider with its value shown at the end. */
@Composable
fun LabeledSlider(label: String, value: Float, range: ClosedFloatingPointRange<Float>, valueLabel: String, steps: Int = 0, onChange: (Float) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.width(96.dp), style = MaterialTheme.typography.bodyMedium)
        ValueSlider(value, onChange, range, Modifier.weight(1f).semantics { contentDescription = label }, steps = steps)
        Text(valueLabel, Modifier.width(64.dp).padding(start = 8.dp), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** A color well: a swatch that opens the color picker. */
@Composable
fun ColorWell(label: String, color: RgbColor, enabled: Boolean = true, allowsOpacity: Boolean = false, onChange: (RgbColor) -> Unit) {
    var picking by remember { mutableStateOf(false) }
    Box(
        Modifier.size(width = 40.dp, height = 28.dp)
            .background(if (enabled) color.composeColor else color.composeColor.copy(alpha = 0.3f), RoundedCornerShape(6.dp))
            .border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(6.dp))
            .clickable(enabled = enabled, role = Role.Button, onClickLabel = "Change color") { picking = true }
            .semantics { contentDescription = "$label color" },
    )
    if (picking) ColorPickerDialog(label, color, allowsOpacity, onDismiss = { picking = false }) { picking = false; onChange(it) }
}

/** Hue, saturation, brightness (and optionally opacity) sliders, standard swatches, and a hex field. */
@Composable
fun ColorPickerDialog(title: String, initial: RgbColor, allowsOpacity: Boolean, onDismiss: () -> Unit, onPick: (RgbColor) -> Unit) {
    val hsv = remember { FloatArray(3).also { android.graphics.Color.colorToHSV(initial.copy(alpha = 1.0).argb, it) } }
    var hue by remember { mutableFloatStateOf(hsv[0]) }
    var saturation by remember { mutableFloatStateOf(hsv[1]) }
    var brightness by remember { mutableFloatStateOf(hsv[2]) }
    var opacity by remember { mutableFloatStateOf(initial.alpha.toFloat()) }
    fun current(): RgbColor {
        val argb = android.graphics.Color.HSVToColor(floatArrayOf(hue, saturation, brightness))
        return RgbColor(android.graphics.Color.red(argb) / 255.0, android.graphics.Color.green(argb) / 255.0, android.graphics.Color.blue(argb) / 255.0, if (allowsOpacity) opacity.toDouble() else 1.0)
    }
    fun set(color: RgbColor) {
        val values = FloatArray(3)
        android.graphics.Color.colorToHSV(color.copy(alpha = 1.0).argb, values)
        hue = values[0]; saturation = values[1]; brightness = values[2]
    }
    var hex by remember { mutableStateOf(initial.hex) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.fillMaxWidth().heightIn(min = 40.dp).background(current().composeColor, RoundedCornerShape(8.dp)).border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(8.dp)))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (swatch in swatches) {
                        Box(
                            Modifier.size(28.dp).background(swatch.composeColor, RoundedCornerShape(14.dp)).border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(14.dp))
                                .clickable(onClickLabel = swatch.hex) { set(swatch); hex = current().hex },
                        )
                    }
                }
                LabeledSlider("Hue", hue, 0f..360f, "${hue.toInt()}°") { hue = it; hex = current().hex }
                LabeledSlider("Saturation", saturation, 0f..1f, "${(saturation * 100).toInt()}%") { saturation = it; hex = current().hex }
                LabeledSlider("Brightness", brightness, 0f..1f, "${(brightness * 100).toInt()}%") { brightness = it; hex = current().hex }
                if (allowsOpacity) LabeledSlider("Opacity", opacity, 0.1f..1f, "${(opacity * 100).toInt()}%") { opacity = it }
                OutlinedTextField(
                    value = hex,
                    onValueChange = { typed ->
                        hex = typed
                        parseHex(typed)?.let(::set)
                    },
                    label = { Text("Hex") },
                    singleLine = true,
                )
            }
        },
        confirmButton = { TextButton(onClick = { onPick(current()) }) { Text("Done") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

/** Highlighter and text colors to start from. */
private val swatches = listOf(
    RgbColor.rgb255(21, 89, 179), RgbColor.rgb255(24, 129, 74), RgbColor.rgb255(197, 42, 49), RgbColor.rgb255(124, 58, 160),
    RgbColor.rgb255(255, 236, 105), RgbColor.rgb255(140, 226, 222), RgbColor.rgb255(255, 168, 168), RgbColor.black,
)

private fun parseHex(text: String): RgbColor? {
    val digits = text.trim().removePrefix("#")
    if (digits.length != 6) return null
    val value = digits.toIntOrNull(16) ?: return null
    return RgbColor.rgb255((value shr 16) and 0xFF, (value shr 8) and 0xFF, value and 0xFF)
}

/** A short explanatory note under a control. */
@Composable
fun Note(text: String, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = color)
}

/** Formats a fraction as a whole percentage. */
fun percent(value: Double) = String.format(Locale.ROOT, "%d%%", Math.round(value * 100))
