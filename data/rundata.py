import matplotlib.pyplot as plt
import seaborn as sns
import pandas as pd
import os

# 讀取合併後的數據
current_dir = os.path.dirname(os.path.abspath(__file__))
combined_df = pd.read_csv(os.path.join(current_dir, "combined_centroids_with_seattle.csv"))

plt.figure(figsize=(10, 6))

# 1. 先畫出德州的所有郡縣（藍色點）
tx_data = combined_df[combined_df['county_name'] != 'seattle (city)']
plt.scatter(tx_data['lon'], tx_data['lat'], color='royalblue', alpha=0.6, label='Texas Counties')

# 2. 突出顯示新加入的西雅圖（超大紅色星星）
seattle_data = combined_df[combined_df['county_name'] == 'seattle (city)']
plt.scatter(seattle_data['lon'], seattle_data['lat'], color='crimson', s=250, marker='*', label='Seattle (City)')

# 3. 設定圖表標題與標籤
plt.title("Visualizing Texas Counties and Seattle Location", fontsize=14)
plt.xlabel("Longitude")
plt.ylabel("Latitude")
plt.grid(True, linestyle='--', alpha=0.5)
plt.legend()

# 4. 顯示圖片
plt.show()