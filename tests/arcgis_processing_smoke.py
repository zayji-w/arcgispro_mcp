"""Optional ArcGIS Pro Python smoke test. Writes only to a new temporary directory."""
import json
from pathlib import Path
import tempfile
import arcpy
import numpy as np


def run():
    catalog = json.loads((Path(__file__).resolve().parents[1] / 'gp_catalog.json').read_text(encoding='utf-8'))['tools']
    folder = Path(tempfile.mkdtemp(prefix='arcgispro_mcp_'))
    print('Test outputs:', folder)
    gdb = Path(arcpy.management.CreateFileGDB(str(folder), 'result.gdb')[0])

    def execute(tool, output, **params):
        spec = catalog[tool]
        values = {name: field.get('default') for name, field in spec['params'].items()}
        values.update(params)
        args = []
        for arg in spec['arguments']:
            if arg.get('generated_output'):
                args.append(str(output))
            elif 'literal' in arg:
                args.append(arg['literal'])
            else:
                value = values[arg['param']]
                args.append(' '.join(map(str, value)) if isinstance(value, list) else value)
        if tool == 'management.CreateFishnet':
            arcpy.management.CreateFishnet(*args)
        else:
            arcpy.gp.KernelDensity_sa(*args)

    with arcpy.EnvManager(outputCoordinateSystem=arcpy.SpatialReference(32650), overwriteOutput=False,
                          scratchWorkspace=str(folder)):
        extent = dict(origin_coord=[500000, 3500000], y_axis_coord=[500000, 3500300],
                      corner_coord=[500400, 3500300])
        execute('management.CreateFishnet', gdb / 'grid', **extent, number_rows=3, number_columns=4, labels='LABELS')
        labels = str(gdb / 'grid_label')
        with arcpy.da.SearchCursor(labels, ['SHAPE@XY']) as rows:
            points = sorted(row[0] for row in rows)
        assert int(arcpy.management.GetCount(str(gdb / 'grid'))[0]) == len(points) == 12
        assert points[0] == (500050, 3500050) and points[-1] == (500350, 3500250)
        lines = str(gdb / 'lines')
        execute('management.CreateFishnet', lines, **extent, cell_width=100, cell_height=100, geometry_type='POLYLINE')
        assert arcpy.Describe(lines).shapeType == 'Polyline' and int(arcpy.management.GetCount(lines)[0]) > 0
        arcpy.management.AddField(labels, 'weight', 'DOUBLE')
        with arcpy.da.UpdateCursor(labels, ['weight']) as rows:
            for row in rows:
                rows.updateRow([2.0])

        def density(name, **params):
            target = folder / (name + '.tif')
            execute('sa.KernelDensity', target, cell_size=10, **params)
            raster = arcpy.Raster(str(target))
            pixels = arcpy.RasterToNumPyArray(raster, nodata_to_value=0)
            assert raster.spatialReference.factoryCode == 32650 and raster.meanCellWidth == 10
            assert raster.bandCount == 1 and np.isfinite(pixels).all() and pixels.max() > 0
            print(name, pixels.shape, float(pixels.max()))
            return pixels

        simple = density('simple', input_path=labels, search_radius=120)
        weighted = density('weighted', input_path=labels, population_field='weight', search_radius=120)
        assert np.allclose(weighted, 2 * simple)
        density('line_density', input_path=lines)
        print('Fishnet and kernel density checks passed.')


if __name__ == '__main__':
    run()
