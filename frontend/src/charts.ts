import {init,use} from 'echarts/core';
import {BarChart,LineChart,HeatmapChart} from 'echarts/charts';
import {GridComponent,TooltipComponent,LegendComponent,VisualMapComponent} from 'echarts/components';
import {CanvasRenderer} from 'echarts/renderers';
use([BarChart,LineChart,HeatmapChart,GridComponent,TooltipComponent,LegendComponent,VisualMapComponent,CanvasRenderer]);
export {init};
