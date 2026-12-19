# FilmGo

面向胶卷相机的 Android 反射式测光表。支持快速点测光和专业多分区测光，使用 Flutter 和 Android Camera2 开发。

[下载 FilmGo 1.0.0 安卓安装包](https://github.com/zhaoo/film-go/releases/download/v1.0.0/FilmGo-1.0.0.apk) · [查看发布记录](https://github.com/zhaoo/film-go/releases)

## 操作

- 快速测光默认读取中央区域。点选画面切换至点测光，再点同一测点可回到中央测光。点底部白色按钮锁定，出现红点后再点一次恢复实时测光。
- 左滑进入专业测光，右滑回到快速测光。也可以点左上角 FilmGo 切换。
- 专业模式下，首个测点会定格画面。继续点选可比较各点的相对档差，默认按最亮和最暗两点的曝光值中点计算。过暗或过亮、已无法分辨亮度的测点会被排除。点已有测点可将它置于 0 至 X 区、恢复明暗中点或移除。点底部按钮清空测点并恢复取景。
- 在光圈或快门数字上上下滑动，另一项按整档联动。轻点数字或 ISO 横滑选档，点中间双箭头上下浏览等效组合。轻点选项或取景画面应用，系统返回键取消。ISO 保存在本机。

## 构建与验证

本地使用 Flutter 3.24.5、JDK 17 和 Android SDK 34。安装包适用于 Android 7.0 及以上的 ARMv7、ARM64 和 x86_64 设备。后置相机需要提供实际曝光时间、感光度和光圈数据。

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
(cd android && ./gradlew :app:testReleaseUnitTest :app:lintRelease)
```

首次构建 APK 时，Flutter 会生成 Gradle Wrapper。本地开发可以直接运行 `flutter run`。

发布构建使用 `flutter build apk --release`，输出为 `build/app/outputs/flutter-apk/app-release.apk`。构建读取本机 `~/.android/filmgo/release.p12` 和 `~/.android/filmgo/release.pass`，密钥别名为 `filmgo`。这两个文件仅保存在仓库外，后续覆盖安装需沿用同一签名。

1.0.0 使用独立发布签名。已安装调试签名的 0.1.0 测试版时，请先记下胶卷 ISO，再卸载旧版安装新包。

## 测光范围与校准

ISO 25–6400，光圈 ƒ/1–ƒ/64，快门 30 秒至 1/32000 秒。按手机曝光时间、光圈和有效感光度计算 EV100，再用同帧预览的局部亮度估算测点与中灰的档差。相机定格画面只保留在内存中。

不同机型的预览色调处理会影响结果。校准时，将独立测光表设为 ISO 100，用反射测光方式读取均匀照明的灰卡。让灰卡占满 FilmGo 取景画面并锁定读数。点左上角 FilmGo，选择「测光校准」，滑动至校准后 EV100 与参考值最接近。点画面应用，点「归零」清除修正。

修正范围为 ±3 EV，步长为 1/3 档。正值提高测得的 EV，光圈相同时推荐快门更快。修正保存在本机，同时适用于两种模式。它只能平移总体读数，无法恢复高光或暗部已经丢失的细节。
