# GP 目录 v2 参考与扩展指南

`gp_catalog.json` 是地理处理能力的唯一事实源。普通工具按目录装配参数。渔网范围、核密度权重及输出校验由原生端补充处理。所有目录工具均可通过 pro_run_gp 提交。

## 1. 顶层结构

```json
{
  "catalog_version": 2,
  "runtime": { "max_parameters": 24, "max_inputs": 8, "default_attach": true },
  "tools": { "<tool name>": { ... } }
}
```

- `catalog_version` 必须为 `2`；原生端启动时校验失败会以 `CAPABILITY_UNAVAILABLE` 安全停用 GP。
- 除单独允许的 sa.KernelDensity 外，工具名必须匹配 `^(analysis|management|conversion|dataManagement)\.[A-Za-z][A-Za-z0-9_]{0,63}$`，并且必须等于 ArcGIS Pro `Geoprocessing.ExecuteToolAsync` 可识别的工具名（如 `analysis.Buffer`）。

提交任务时传入 `project_id` 和 `map_id`。目录输出绑定前，会复核提交时的工程和地图。如果工程已切换或目标地图已失效，已写出的结果仍可在任务输出目录读取。用 `pro_job_status` 查看 `map_binding` 和警告。

## 2. 工具条目

```json
"analysis.Buffer": {
  "label": "缓冲 Buffer",
  "category": "proximity",
  "risk": "write_new_output",
  "parameter_order": ["in_features","out_feature_class","buffer_distance_or_field","line_side","line_end_type","dissolve_option","dissolve_field","method"],
  "params": { ... },
  "arguments": [ ... ],
  "output": { "kind": "feature_class", "name_param": "output_name", "default_name": "buffer" },
  "environment": { "output_crs_from": "input_path" },
  "requires_same_gcs": false
}
```

| 字段 | 必填 | 含义 |
|---|---|---|
| `label` / `category` | 否 | 展示与分组 |
| `risk` | 是 | `write_new_output`（只新建输出）或 `read_only`（选择类）。会原地改写/删除数据的工具不允许登记 |
| `parameter_order` | 否 | **文档用途**：记录 ArcGIS 工具的位置参数顺序，便于审计与对照 ArcPy 签名；执行时以 `arguments` 为准 |
| `params` | 是 | 命名参数 schema，见 §3 |
| `arguments` | 是 | 位置参数装配计划，见 §4 |
| `output` | 是 | 输出类型与命名 |
| `environment` | 否 | `output_crs_from`：把哪个输入数据集的坐标系作为 GP 环境输出坐标系（`null` 表示不设置） |
| `requires_same_gcs` | 否 | 多输入工具是否要求相同地理坐标系；不同则提交即报 `DATUM_TRANSFORM_REQUIRED` |

### output.kind

| 值 | 含义 | 校验与绑定 |
|---|---|---|
| `feature_class` | 单要素类输出 | 描述 + 计数 + 加到目标地图 |
| raster | 独立 TIFF | 验证坐标系、像元大小、波段数后加入目标地图 |
| `table` | 单表输出 | 描述 + 计数，不绑图层 |
| `feature_classes` | 输出是一个新建 GDB，内含多个要素类 | 枚举 GDB 内全部要素类，逐个描述并绑定 |
| `selection` | 选择类工具，无数据输出 | 返回 `{layer_id, selected_count, name}` |

`name_param` 必须指向一个 `output_name` 类型参数；`default_name` 是缺省输出名（同目录内不同工具可以重复，因为输出 GDB 按任务隔离）。

## 3. params（参数 schema）

| 类型 | JSON 值 | 校验 | 生成的 GP 值 |
|---|---|---|---|
| `dataset` | 字符串路径 | 本机绝对路径、shapefile 四件套、GDB 要素类存在；`geometry` 白名单 | 规范化路径字符串 |
| `dataset_list` | 数组或 `;` 分隔字符串 | 每个元素同上；`min_items`/`max_items` | `;` 拼接字符串 |
| `number` / `distance` | 数字 | `min` / `max` 闭区间 | double |
| `integer` | 整数 | 范围 | int |
| `wkid` | 整数 | 范围 | `SpatialReferenceBuilder.CreateSpatialReference(wkid)` |
| `boolean` | true/false | — | bool |
| `enum` | 字符串 | `values` 封闭域 | 字符串 token |
| `unit` | 字符串 | `values` 封闭域 | 与 `distance` 组合为 `"2 Meters"` |
| `string` | 字符串 | `max_length`、`pattern`（正则） | 字符串 |
| `statistics_fields` | 字符串 | `字段 SUM` 或 `字段1 SUM;字段2 MEAN`（统计量白名单） | 原样 |
| `field` | 字符串 | 字段名正则；提交时校验字段在数据集中存在 | 字段名 |
| `field_list` | 数组或 `;` 字符串 | 同上逐个校验 | `;` 拼接 |
| `output_name` | 字符串 | `^[A-Za-z][A-Za-z0-9_]{0,63}$` | 输出名 |
| xy | [x, y] | 两个有限数 | 以空格分隔的坐标 |
| weight_field | NONE 或数值字段名 | 校验字段存在性和类型 | 字符串 |
| `map_layer` | 字符串 `layer_id` | 在目标地图中解析为 FeatureLayer | Layer 对象（MCT 创建） |

公共字段：

- `required`: 缺失报 `INVALID_ARGUMENT`。
- `default`: 缺省值（会参与幂等指纹）。
- `required_if`: `{"其他参数": ["取值", ...]}`，条件满足时该参数必填（如 Buffer 的 `dissolve_field` 在 `dissolve_option=LIST` 时必填）。
- `dataset_param`: `field` / `field_list` 校验存在性所依赖的数据集参数。
- `geometry`: 允许的几何类型（`Point`/`Multipoint`/`Polyline`/`Polygon`）。
- `min_items` / `max_items` / `min` / `max` / `max_length` / `pattern` / `values`。

## 4. arguments（位置参数装配）

数组顺序就是 `ExecuteToolAsync` 的位置参数顺序。每项**恰好**一个来源：

| 来源 | 写法 | 含义 |
|---|---|---|
| 命名参数 | `{"param":"input_path"}` | 取 `params` 中的值；缺失时填 `null` |
| 生成的输出路径 | `{"generated_output":true}` | `<job>/result.gdb/<output_name>` |
| 生成的输出 GDB | `{"generated_gdb":true}` | `<job>/result.gdb`（用于 `conversion.FeatureClassToGeodatabase`） |
| 常量 | `{"literal":"ALL"}` / `{"literal":null}` | 固定 GP token / 空位 |
| 距离+单位 | `{"distance_unit":true}` | 由 `distance` + `unit` 组合为 `"2 Meters"` |
| 空间参考 | `{"spatial_reference":{"param":"target_wkid"}}` | 用 wkid 构造 `SpatialReference` |

执行器会删除**末尾**的 `null` 参数（ArcGIS 允许省略尾部可选参数），但保留中间 `null`（例如 SpatialJoin 的 `field_mapping`）。中间的 `null` 已实测被 `ExecuteToolAsync` 接受。

## 5. 新增一个工具（示例：`analysis.SymDiff` 之外的 `analysis.Frequency`）

1. 用 ArcPy 确认工具名与位置参数顺序（权威来源）：

```powershell
& '<ProInstallDir>\bin\Python\envs\arcgispro-py3\python.exe' -c "import arcpy,inspect;print(inspect.signature(arcpy.analysis.Frequency))"
```

2. 在 `gp_catalog.json` 的 `tools` 增加条目，把参数按上表拆成 `params` 与 `arguments`。
3. 运行离线校验：

```powershell
dotnet run --project tests\Native.CoreChecks\Native.CoreChecks.csproj -c Release
.venv\Scripts\python.exe -m unittest discover -s tests -p "test_*.py"
```

4. 构建并部署（Pro 关闭）：`scripts\build.ps1`、`scripts\deploy.ps1 -Apply`。
5. 用独立客户端或 `pro_run_gp` 冒烟，`pro_job_status` 检查 `outputs` / `validation` / `map_binding`。

> 不允许登记会原地修改/删除输入或执行任意代码的工具；如果确实需要，先在 `management.CopyFeatures` 生成的副本上操作，或走后续版本的显式确认策略。

## 6. 当前目录清单（29）

| 工具 | 输出 | 关键参数 |
|---|---|---|
| `analysis.Clip` | 要素类 | `input_path`, `clip_path`(面) |
| `analysis.PairwiseClip` | 要素类 | 同上 |
| `analysis.Buffer` | 要素类 | `distance`,`unit`,`line_side`,`line_end_type`,`dissolve_option`(,`dissolve_field`),`method` |
| `analysis.PairwiseBuffer` | 要素类 | `distance`,`unit`,`dissolve_option`,`dissolve_field`,`method` |
| `analysis.MultipleRingBuffer` | 要素类 | `distances`（如 `"2;4"`）,`unit`,`dissolve_option`,`outside_only`,`method` |
| `management.Dissolve` | 要素类 | `dissolve_field`,`statistics_fields`,`multi_part`,`unsplit_lines` |
| `analysis.PairwiseDissolve` | 要素类 | `dissolve_field`,`statistics_fields`,`multi_part` |
| `analysis.Intersect` | 要素类 | `input_paths`(≥2),`join_attributes`,`output_type` |
| `analysis.PairwiseIntersect` | 要素类 | 同上 |
| `analysis.Union` | 要素类 | `input_paths`(≥2,面),`join_attributes` |
| `analysis.Erase` / `analysis.PairwiseErase` | 要素类 | `input_path`,`erase_path`(面) |
| `analysis.Identity` | 要素类 | `input_path`,`identity_path`,`join_attributes` |
| `analysis.SymDiff` | 要素类 | `input_path`,`update_path`,`join_attributes` |
| `analysis.SpatialJoin` | 要素类 | `target_path`,`join_path`,`join_operation`,`join_type`,`match_option`,`search_distance` |
| `management.MinimumBoundingGeometry` | 要素类 | `geometry_type`,`group_option`,`group_field` |
| `management.FeatureToPoint` | 要素类 | `point_location` |
| `management.PolygonToLine` / `management.FeatureToLine` | 要素类 | 面输入 |
| `management.MultipartToSinglepart` | 要素类 | — |
| `management.Project` | 要素类 | `target_wkid`,`transform_method`,`preserve_shape` |
| `management.Merge` | 要素类 | `input_paths` |
| `management.CopyFeatures` | 要素类 | — |
| `conversion.FeatureClassToGeodatabase` | 多要素类 GDB | `input_paths` |
| `analysis.Statistics` | 表 | `statistics_fields`,`case_field` |
| `management.SelectLayerByAttribute` | 选择 | `layer_id`,`where_clause`,`selection_type`,`invert_where_clause` |
| `management.SelectLayerByLocation` | 选择 | `layer_id`,`select_features_path`,`overlap_type`,`search_distance`,`selection_type` |
| `management.CreateFishnet` | 渔网要素和可选中心点 | `template_path` 或 `wkid` 与坐标，网格大小或行列数 |
| `sa.KernelDensity` | 单波段 TIFF | `input_path`, `population_field`, `cell_size`, `search_radius`, `method` |

## 7. 创建渔网与核密度

两个工具都需要 `project_id`、`map_id` 和唯一的 `idempotency_key`。下例只展示业务参数。直接调用封装时将它们与三个公共参数并列。调用 `pro_run_gp` 时将它们放入 `parameters`，并将 `tool` 设为对应的目录名。使用 `pro_job_status` 读取结果和地图加载状态。原数据保持不变。

### pro_create_fishnet（management.CreateFishnet）

按模板要素的外包矩形创建 500 × 500 的格网，并生成中心点。尺寸单位跟随模板坐标系。以米为单位时才表示 500 米。边缘网格可以超出模板边界，如需行政区内网格，请另行裁剪。

```json
{"template_path":"D:\\data\\study_area.shp","cell_width":500,"cell_height":500,"labels":"LABELS","output_name":"grid500"}
```

按指定坐标系和范围创建 3 行 4 列的网格。

```json
{"wkid":32650,"origin_coord":[500000,3500000],"corner_coord":[500400,3500300],"number_rows":3,"number_columns":4}
```

- 模板模式由原生端读取范围和坐标系，不再传坐标或 WKID。显式坐标模式下，`y_axis_coord` 默认为正北方向，可提供另一个坐标对定义旋转方向。
- 给定范围时每个方向分别指定尺寸或数量，未指定项用 0 表示。省略对角点且无模板时，宽、高、行数和列数必须全部为正。
- 默认生成面 `POLYGON`，也支持 `POLYLINE`。默认 `NO_LABELS` 仅返回渔网。选择 `LABELS` 时，`outputs[1].path` 为同一地理数据库中以 `_label` 结尾的中心点要素类。

### pro_kernel_density（sa.KernelDensity）

需要 Spatial Analyst。下例使用米制投影的点数据，像元大小为 50 米，搜索半径为 1000 米，每个点权重为 1，结果表示每平方千米的密度。

```json
{"input_path":"D:\\data\\poi.shp","population_field":"NONE","cell_size":50,"search_radius":1000,"area_unit_scale_factor":"SQUARE_KILOMETERS","out_cell_values":"DENSITIES","method":"PLANAR","output_name":"poi_kd"}
```

- 支持点、多点和线。可将 `population_field` 替换为数值字段名。`cell_size` 和 `search_radius` 可省略，由 ArcGIS 确定，填写时必须大于零。像元大小使用输入坐标系的地图单位。线要素请先投影并使用 PLANAR。地理坐标的点数据请使用 `GEODESIC`，若需按米指定分辨率，请先投影到合适的米制坐标系。
- `out_cell_values` 可改为 `EXPECTED_COUNTS`。可选 `barrier_path` 接受与输入同坐标系的线或面。`outputs[0].path` 可直接传给 `pro_describe_raster`。作业验证覆盖栅格元数据，不代表对核密度分析的统计有效性做出判断。

### 可选实算检查

使用 ArcGIS Pro 自带的 Python 运行 tests/arcgis_processing_smoke.py。脚本使用目录中的参数顺序，在临时目录生成 12 个网格和中心点，检查中心点坐标、线渔网、线核密度以及双倍权重的逐像元结果。运行需要 Spatial Analyst，不会打开或保存地图工程。地图绑定需在已连接新版插件的测试工程中另行核对。
