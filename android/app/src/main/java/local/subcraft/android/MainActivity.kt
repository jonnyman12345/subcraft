package local.subcraft.android

import android.content.Context
import android.content.Intent
import android.graphics.Color as AndroidColor
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import kotlinx.coroutines.delay
import java.util.Locale

private val Base = Color(0xFF191B20)
private val SurfaceColor = Color(0xFF212329)
private val Dim = Color(0xFFA5ABB7)
private val BlueInk = Color(0xFF66ADFF)
private val Focus = Color(0xFF213B59)
private val Orange = Color(0xFFFFB74D)
private val Green = Color(0xFF7ED9A0)

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
        )
        setContent { SubCraftTheme { SubCraftApp() } }
    }
}

@Composable
private fun SubCraftTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = BlueInk,
            onPrimary = Color(0xFF0B1B2B),
            background = Base,
            onBackground = Color.White,
            surface = SurfaceColor,
            onSurface = Color.White,
            surfaceVariant = Color(0xFF2A2D35),
            onSurfaceVariant = Dim,
            primaryContainer = Focus,
            onPrimaryContainer = Color.White,
        ),
        content = content,
    )
}

private fun queryName(ctx: Context, uri: Uri): String {
    try {
        ctx.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (i >= 0) c.getString(i)?.let { if (it.isNotBlank()) return it }
            }
        }
    } catch (_: Throwable) {
    }
    return uri.lastPathSegment ?: "视频"
}

private fun suggestFileName(videoName: String, ext: String): String {
    val base = videoName.substringBeforeLast('.', videoName).ifBlank { "字幕" }
    return "$base-字幕.$ext"
}

@Composable
private fun SubCraftApp(vm: MainViewModel = viewModel()) {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val exo = remember { ExoPlayer.Builder(ctx).build() }
    DisposableEffect(exo) { onDispose { exo.release() } }

    LaunchedEffect(vm.videoUri) {
        val uri = vm.videoUri
        if (uri != null) {
            exo.setMediaItem(MediaItem.fromUri(uri))
            exo.prepare()
            exo.playWhenReady = false
        } else {
            exo.clearMediaItems()
        }
    }

    DisposableEffect(exo, vm) {
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY) vm.onPlayerDuration(exo.duration / 1000.0)
            }
            override fun onPlayerError(e: PlaybackException) {
                vm.notify("无法播放：${e.message}")
            }
        }
        exo.addListener(listener)
        onDispose { exo.removeListener(listener) }
    }

    var position by remember { mutableDoubleStateOf(0.0) }
    var playing by remember { mutableStateOf(false) }
    LaunchedEffect(exo) {
        while (true) {
            position = (exo.currentPosition / 1000.0).coerceAtLeast(0.0)
            playing = exo.isPlaying
            delay(80)
        }
    }

    var editing by remember { mutableStateOf<Cue?>(null) }
    var showSpeech by remember { mutableStateOf(false) }
    var exportExt by remember { mutableStateOf("srt") }

    val videoPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            try {
                ctx.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: Throwable) {
            }
            vm.openVideo(uri, queryName(ctx, uri))
        }
    }
    val subsPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            try {
                val text = ctx.contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
                vm.clearMessages()
                vm.importSubs(text)?.let { vm.notify(it) }
            } catch (e: Throwable) {
                vm.notify("导入失败：${e.message}")
            }
        }
    }
    val exportPicker = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
        if (uri != null) {
            try {
                ctx.contentResolver.openOutputStream(uri)?.use { os ->
                    os.write(vm.exportText(exportExt == "vtt").toByteArray(Charsets.UTF_8))
                }
                vm.notify("已导出 ${exportExt.uppercase()}")
            } catch (e: Throwable) {
                vm.notify("导出失败：${e.message}")
            }
        }
    }

    Column(Modifier.fillMaxSize().background(Base).systemBarsPadding().imePadding()) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp).padding(top = 6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("SubCraft", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.width(8.dp))
                Text(
                    vm.videoName.ifBlank { "手机字幕工作台" },
                    color = Dim, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (playing) Text("播放中", color = BlueInk, fontSize = 11.sp)
            }
            Spacer(Modifier.height(6.dp))
            Row(
                Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                BarButton("打开视频") { videoPicker.launch(arrayOf("video/*")) }
                BarButton("导入字幕") {
                    if (vm.videoUri == null) vm.notify("请先打开视频，再导入字幕") else subsPicker.launch(arrayOf("*/*"))
                }
                BarButton("语音识别") {
                    if (vm.videoUri == null) vm.notify("请先打开视频") else showSpeech = true
                }
                BarButton("导出SRT") {
                    if (vm.cues.isEmpty()) vm.notify("还没有字幕可导出") else {
                        exportExt = "srt"
                        exportPicker.launch(suggestFileName(vm.videoName, "srt"))
                    }
                }
                BarButton("导出VTT") {
                    if (vm.cues.isEmpty()) vm.notify("还没有字幕可导出") else {
                        exportExt = "vtt"
                        exportPicker.launch(suggestFileName(vm.videoName, "vtt"))
                    }
                }
                BarButton("撤销", enabled = vm.canUndo) { vm.undo() }
                BarButton("重做", enabled = vm.canRedo) { vm.redo() }
            }
            val msg = vm.error ?: vm.status
            if (msg.isNotBlank()) {
                Spacer(Modifier.height(4.dp))
                Text(
                    msg,
                    color = if (vm.error != null) Orange else Dim,
                    fontSize = 11.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
            }
        }
        Spacer(Modifier.height(6.dp))

        Box(Modifier.fillMaxWidth().height(236.dp).background(Color.Black)) {
            AndroidView(
                factory = { c ->
                    PlayerView(c).apply {
                        player = exo
                        useController = false
                        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    }
                },
                modifier = Modifier.fillMaxSize(),
            )
            if (vm.videoUri == null) {
                Text(
                    "点「打开视频」选择手机里的 MP4 / WebM / MKV",
                    color = Dim, fontSize = 13.sp, textAlign = TextAlign.Center,
                    modifier = Modifier.align(Alignment.Center).padding(horizontal = 24.dp),
                )
            }
            val active = vm.cues.firstOrNull { position >= it.start && position < it.end }
            if (active != null) {
                Column(
                    Modifier.align(Alignment.BottomCenter)
                        .padding(horizontal = 10.dp)
                        .padding(bottom = 14.dp)
                        .background(Color.Black.copy(alpha = 0.62f), RoundedCornerShape(4.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        active.text, color = Color.White, fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center,
                    )
                    if (active.sub.isNotBlank()) {
                        Text(
                            active.sub, color = Color.White.copy(alpha = 0.85f),
                            fontSize = 12.sp, textAlign = TextAlign.Center,
                        )
                    }
                }
            }
        }

        Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp).padding(top = 4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(vm.clock(position), color = BlueInk, fontSize = 12.sp, fontFamily = FontFamily.Monospace)
                Text(" / " + vm.clock(vm.duration), color = Dim, fontSize = 12.sp, fontFamily = FontFamily.Monospace)
                Spacer(Modifier.weight(1f))
                BarButton(if (playing) "暂停" else "播放") {
                    if (vm.videoUri == null) {
                        vm.notify("请先打开视频")
                    } else if (exo.isPlaying) {
                        exo.pause()
                    } else {
                        if (exo.playbackState == Player.STATE_ENDED) exo.seekTo(0)
                        exo.play()
                    }
                }
                BarButton("上一条") {
                    val prev = vm.cues.lastOrNull { it.end <= position - 0.05 } ?: vm.cues.firstOrNull()
                    if (prev != null) {
                        exo.pause()
                        exo.seekTo((prev.start * 1000).toLong())
                        vm.selectedId = prev.id
                    }
                }
                BarButton("下一条") {
                    val next = vm.cues.firstOrNull { it.start > position + 0.05 }
                    if (next != null) {
                        exo.pause()
                        exo.seekTo((next.start * 1000).toLong())
                        vm.selectedId = next.id
                    }
                }
            }
            val maxDur = if (vm.duration > 0) vm.duration.toFloat() else 1f
            Slider(
                value = position.toFloat().coerceIn(0f, maxDur),
                onValueChange = { exo.seekTo((it * 1000).toLong()) },
                valueRange = 0f..maxDur,
                modifier = Modifier.height(28.dp),
            )
        }

        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("字幕 ${vm.cues.size}", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Medium)
            Spacer(Modifier.weight(1f))
            TextButton(onClick = {
                if (vm.videoUri == null) {
                    vm.notify("请先打开视频")
                } else {
                    vm.addCue(position)
                    if (vm.error == null) {
                        vm.cues.firstOrNull { it.id == vm.selectedId }?.let { editing = it }
                    }
                }
            }) { Text("+ 添加", fontSize = 13.sp) }
        }
        HorizontalDivider(color = Color.White.copy(alpha = 0.10f))

        if (vm.cues.isEmpty()) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Text(
                    "还没有字幕。点「语音识别」自动生成，或「+ 添加」手动输入。",
                    color = Dim, fontSize = 13.sp, textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 28.dp),
                )
            }
        } else {
            LazyColumn(
                Modifier.fillMaxWidth().weight(1f),
                contentPadding = PaddingValues(8.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                itemsIndexed(vm.cues, key = { _, c -> c.id }) { i, c ->
                    val selected = vm.selectedId == c.id
                    Row(
                        Modifier.fillMaxWidth()
                            .background(if (selected) Focus else Color.Transparent, RoundedCornerShape(8.dp))
                            .clickable {
                                vm.selectedId = c.id
                                exo.pause()
                                exo.seekTo((c.start * 1000).toLong())
                            }
                            .padding(horizontal = 8.dp, vertical = 6.dp),
                    ) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(String.format(Locale.US, "%02d", i + 1), color = BlueInk, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                Spacer(Modifier.width(6.dp))
                                Text(
                                    "${Subs.stamp(c.start)} → ${Subs.stamp(c.end)}",
                                    color = Dim, fontSize = 10.sp, fontFamily = FontFamily.Monospace,
                                )
                            }
                            Spacer(Modifier.height(2.dp))
                            Text(c.text, color = Color.White, fontSize = 14.sp)
                            if (c.sub.isNotBlank()) Text(c.sub, color = Dim, fontSize = 12.sp)
                        }
                        TextButton(onClick = { editing = c }) { Text("改", fontSize = 12.sp) }
                        TextButton(onClick = { vm.deleteCue(c.id) }) { Text("删", color = Color(0xFFFF8A80), fontSize = 12.sp) }
                    }
                }
            }
        }
    }

    editing?.let { cue -> CueDialog(cue, vm) { editing = null } }
    if (showSpeech) SpeechDialog(vm) { showSpeech = false }
}

@Composable
private fun BarButton(label: String, enabled: Boolean = true, onClick: () -> Unit) {
    TextButton(
        onClick = onClick,
        enabled = enabled,
        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 0.dp),
        modifier = Modifier.height(32.dp),
        shape = RoundedCornerShape(7.dp),
        colors = ButtonDefaults.textButtonColors(
            containerColor = Color(0xFF2A2D35),
            contentColor = Color.White,
            disabledContainerColor = Color(0xFF23252B),
            disabledContentColor = Dim.copy(alpha = 0.5f),
        ),
    ) { Text(label, fontSize = 12.sp) }
}

@Composable
private fun CueDialog(cue: Cue, vm: MainViewModel, onDismiss: () -> Unit) {
    var start by remember(cue.id) { mutableStateOf(Subs.stamp(cue.start)) }
    var end by remember(cue.id) { mutableStateOf(Subs.stamp(cue.end)) }
    var text by remember(cue.id) { mutableStateOf(cue.text) }
    var sub by remember(cue.id) { mutableStateOf(cue.sub) }
    var err by remember(cue.id) { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = SurfaceColor,
        title = { Text("编辑字幕") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = start, onValueChange = { start = it },
                        label = { Text("开始") }, singleLine = true, modifier = Modifier.weight(1f),
                    )
                    OutlinedTextField(
                        value = end, onValueChange = { end = it },
                        label = { Text("结束") }, singleLine = true, modifier = Modifier.weight(1f),
                    )
                }
                Text("时间支持秒数或 时:分:秒.毫秒（如 00:01:23,500）", color = Dim, fontSize = 11.sp)
                OutlinedTextField(
                    value = text, onValueChange = { text = it },
                    label = { Text("第一行") }, modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = sub, onValueChange = { sub = it },
                    label = { Text("第二行 · 可选（译文）") }, modifier = Modifier.fillMaxWidth(),
                )
                err?.let { Text(it, color = Orange, fontSize = 12.sp) }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val a = Subs.parseTime(start)
                val b = Subs.parseTime(end)
                if (a == null || b == null) {
                    err = "请检查时间格式"
                    return@TextButton
                }
                val msg = vm.updateCue(cue.copy(start = a, end = b, text = text.trim(), sub = sub.trim()))
                if (msg == null) onDismiss() else err = msg
            }) { Text("应用") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

@Composable
private fun SectionLabel(text: String) {
    Text(text, color = Dim, fontSize = 11.sp, modifier = Modifier.padding(top = 10.dp, bottom = 4.dp))
}

@Composable
private fun ChipRow(
    options: List<Pair<String, String>>,
    selected: String,
    modifier: Modifier = Modifier,
    onSelect: (String) -> Unit,
) {
    Row(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        options.forEach { (id, label) ->
            val on = id == selected
            Text(
                label,
                color = if (on) Color.White else Dim,
                fontSize = 12.sp,
                modifier = Modifier
                    .background(if (on) Color(0xFF2573CF) else Color(0xFF2A2D35), RoundedCornerShape(16.dp))
                    .clickable { onSelect(id) }
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            )
        }
    }
}

@Composable
private fun SpeechDialog(vm: MainViewModel, onDismiss: () -> Unit) {
    var cfg by remember { mutableStateOf(vm.config) }
    fun save(c: SpeechConfig) {
        cfg = c
        vm.updateConfig(c)
    }

    Dialog(
        onDismissRequest = { if (!vm.speechRunning) onDismiss() },
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 20.dp),
            shape = RoundedCornerShape(14.dp),
            color = SurfaceColor,
        ) {
            Column(Modifier.padding(16.dp).verticalScroll(rememberScrollState())) {
                Text("语音识别与翻译", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
                Text("whisper.cpp 在本机识别 · 翻译调用你设置的大模型接口", color = Dim, fontSize = 11.sp)

                SectionLabel("识别语言")
                ChipRow(
                    options = listOf(
                        "auto" to "自动检测", "zh" to "中文", "en" to "English",
                        "ja" to "日本語", "ko" to "한국어",
                    ),
                    selected = cfg.language,
                    onSelect = { save(cfg.copy(language = it)) },
                )

                SectionLabel("识别模型")
                ChipRow(
                    options = Models.options(androidx.compose.ui.platform.LocalContext.current).map { it.first to it.second },
                    selected = cfg.model,
                    onSelect = { save(cfg.copy(model = it)) },
                )

                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Switch(checked = cfg.translate, onCheckedChange = { save(cfg.copy(translate = it)) })
                    Spacer(Modifier.width(6.dp))
                    Text("识别后翻译", color = Color.White, fontSize = 13.sp)
                }
                if (cfg.translate) {
                    Spacer(Modifier.height(4.dp))
                    ChipRow(
                        options = listOf("zh" to "简体中文", "en" to "English"),
                        selected = cfg.target,
                        onSelect = { save(cfg.copy(target = it)) },
                    )
                }

                HorizontalDivider(Modifier.padding(vertical = 8.dp), color = Color.White.copy(alpha = 0.10f))
                Text("大模型接口（OpenAI 兼容）", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Spacer(Modifier.height(6.dp))

                OutlinedTextField(
                    value = cfg.llmBaseURL,
                    onValueChange = { save(cfg.copy(llmBaseURL = it)) },
                    label = { Text("接口地址") },
                    placeholder = { Text("https://api.deepseek.com/v1") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(6.dp))
                OutlinedTextField(
                    value = cfg.llmApiKey,
                    onValueChange = { save(cfg.copy(llmApiKey = it)) },
                    label = { Text("API Key（本地服务可留空）") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(6.dp))
                OutlinedTextField(
                    value = cfg.llmModel,
                    onValueChange = { save(cfg.copy(llmModel = it)) },
                    label = { Text("模型名称") },
                    placeholder = { Text("例如 deepseek-chat") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(6.dp))
                OutlinedTextField(
                    value = cfg.systemPrompt,
                    onValueChange = { save(cfg.copy(systemPrompt = it)) },
                    label = { Text("系统提示词（可选）") },
                    placeholder = { Text("留空使用默认字幕翻译提示词") },
                    minLines = 2,
                    maxLines = 4,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(4.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Switch(checked = cfg.llmFast, onCheckedChange = { save(cfg.copy(llmFast = it)) })
                    Spacer(Modifier.width(4.dp))
                    Text("快速模式", color = Color.White, fontSize = 12.sp)
                    Spacer(Modifier.weight(1f))
                    TextButton(
                        onClick = { vm.testConnection() },
                        enabled = !vm.connectionTesting && !vm.speechRunning,
                    ) { Text(if (vm.connectionTesting) "测试中…" else "测试连接", fontSize = 12.sp) }
                }
                if (vm.connectionText.isNotBlank()) {
                    Text(vm.connectionText, color = Dim, fontSize = 11.sp)
                }
                Text(
                    "快速模式会在请求中附带 reasoning_effort=none，让支持的模型跳过思考过程；接口不认该参数时请关闭。",
                    color = Dim, fontSize = 10.sp,
                )

                if (vm.speechRunning) {
                    Spacer(Modifier.height(10.dp))
                    val p = vm.speechProgress
                    if (p != null) {
                        LinearProgressIndicator(
                            progress = { p.coerceIn(0f, 1f) },
                            modifier = Modifier.fillMaxWidth(),
                        )
                    } else {
                        LinearProgressIndicator(Modifier.fillMaxWidth())
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(vm.speechPhase.ifBlank { "处理中…" }, color = Dim, fontSize = 12.sp)
                }
                if (vm.speechSummary.isNotBlank()) {
                    Spacer(Modifier.height(6.dp))
                    Text(vm.speechSummary, color = Green, fontSize = 12.sp)
                }
                if (vm.speechError.isNotBlank()) {
                    Spacer(Modifier.height(4.dp))
                    Text(vm.speechError, color = Orange, fontSize = 12.sp)
                }

                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("识别会替换当前字幕，可撤销", color = Dim, fontSize = 10.sp, modifier = Modifier.weight(1f))
                    TextButton(onClick = onDismiss, enabled = !vm.speechRunning) { Text("关闭") }
                    if (vm.speechRunning) {
                        TextButton(onClick = { vm.cancelSpeech() }) { Text("取消识别", color = Orange) }
                    } else {
                        Button(
                            onClick = { vm.startSpeech() },
                            enabled = vm.videoUri != null,
                        ) { Text("开始识别") }
                    }
                }
            }
        }
    }
}
