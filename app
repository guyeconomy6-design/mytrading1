import streamlit as st
import yfinance as yf
import pandas as pd
import plotly.graph_objects as go
from datetime import datetime, timedelta

# --- Page Configuration ---
st.set_page_config(page_title="Engulfing Pattern Scanner", layout="wide")
st.title("📈 Engulfing Pattern Scanner & Backtester")
st.markdown("Scan major markets for Bullish/Bearish Engulfing signals with a 1:2 Risk/Reward backtest.")

# --- Sidebar UI ---
st.sidebar.header("Scan Parameters")

asset_group = st.sidebar.selectbox(
    "Select Asset Group",
    ["Forex Majors", "Tech Giants", "Crypto", "Indices"]
)

lookback_period = st.sidebar.selectbox(
    "Lookback Period",
    ["1 Month", "6 Months", "1 Year", "2 Years"],
    index=1
)

timeframe = st.sidebar.radio(
    "Chart Timeframe",
    ["4h", "1d", "1w"],
    index=1
)

# Mapping UI choices to yfinance strings
period_map = {"1 Month": "1mo", "6 Months": "6mo", "1 Year": "1y", "2 Years": "2y"}
ticker_map = {
    "Forex Majors": ["EURUSD=X", "GBPUSD=X", "USDJPY=X", "AUDUSD=X", "USDCAD=X"],
    "Tech Giants": ["AAPL", "NVDA", "TSLA", "MSFT", "AMZN", "META"],
    "Crypto": ["BTC-USD", "ETH-USD", "SOL-USD", "BNB-USD"],
    "Indices": ["^GSPC", "^IXIC", "^DJI", "^FTSE"]
}

selected_tickers = ticker_map[asset_group]

# --- Logic: Pattern Detection & Backtesting ---
def detect_and_backtest(df, ticker):
    signals = []
    # Loop through data (starting from index 1 to compare with previous)
    for i in range(1, len(df)):
        curr = df.iloc[i]
        prev = df.iloc[i-1]
        
        is_bullish = False
        is_bearish = False

        # Bullish Engulfing: Prev Red, Curr Green, Curr Body covers Prev Body
        if prev['Close'] < prev['Open'] and curr['Close'] > curr['Open']:
            if curr['Open'] <= prev['Close'] and curr['Close'] >= prev['Open']:
                is_bullish = True
        
        # Bearish Engulfing: Prev Green, Curr Red, Curr Body covers Prev Body
        elif prev['Close'] > prev['Open'] and curr['Close'] < curr['Open']:
            if curr['Open'] >= prev['Close'] and curr['Close'] <= prev['Open']:
                is_bearish = True

        if is_bullish or is_bearish:
            entry = curr['Close']
            p_type = "Bullish" if is_bullish else "Bearish"
            
            # 1:2 Risk/Reward Calculation
            if is_bullish:
                sl = curr['Low']
                risk = entry - sl
                tp = entry + (risk * 2)
            else:
                sl = curr['High']
                risk = sl - entry
                tp = entry - (risk * 2)
            
            # Backtest outcome (Look at future candles)
            outcome = "Pending"
            if risk > 0:
                for j in range(i + 1, len(df)):
                    high = df.iloc[j]['High']
                    low = df.iloc[j]['Low']
                    
                    if is_bullish:
                        if low <= sl:
                            outcome = "Loss"
                            break
                        if high >= tp:
                            outcome = "Win"
                            break
                    else:
                        if high >= sl:
                            outcome = "Loss"
                            break
                        if low <= tp:
                            outcome = "Win"
                            break
            
            signals.append({
                "Date": df.index[i].strftime('%Y-%m-%d'),
                "Ticker": ticker,
                "Type": p_type,
                "Entry": round(entry, 4),
                "SL": round(sl, 4),
                "TP": round(tp, 4),
                "Outcome": outcome,
                "Index": i
            })
    return signals

# --- Main Execution ---
if st.sidebar.button("Run Market Scan"):
    all_results = []
    data_store = {}

    with st.spinner(f"Fetching data for {asset_group}..."):
        for ticker in selected_tickers:
            df = yf.download(ticker, period=period_map[lookback_period], interval=timeframe)
            if not df.empty:
                # Clean columns for yfinance MultiIndex issues
                if isinstance(df.columns, pd.MultiIndex):
                    df.columns = df.columns.get_level_values(0)
                
                data_store[ticker] = df
                results = detect_and_backtest(df, ticker)
                all_results.extend(results)

    if all_results:
        res_df = pd.DataFrame(all_results)
        
        # Display Metrics
        st.subheader("Scan Summary")
        col1, col2, col3 = st.columns(3)
        col1.metric("Total Patterns", len(res_df))
        col2.metric("Wins", len(res_df[res_df['Outcome'] == "Win"]))
        col3.metric("Losses", len(res_df[res_df['Outcome'] == "Loss"]))

        # Display Table
        st.dataframe(res_df.drop(columns=['Index']), use_container_width=True)

        # --- Plotting ---
        st.subheader("Signal Visualizer")
        selected_signal_date = st.selectbox("Select a signal to view chart", res_df['Date'] + " - " + res_df['Ticker'])
        
        # Get details for the selected chart
        signal_row = res_df[res_df['Date'] + " - " + res_df['Ticker'] == selected_signal_date].iloc[0]
        plot_df = data_store[signal_row['Ticker']]
        idx = signal_row['Index']
        
        # Slice data for focused view (10 before, 20 after)
        start_view = max(0, idx - 10)
        end_view = min(len(plot_df), idx + 25)
        zoom_df = plot_df.iloc[start_view:end_view]

        fig = go.Figure(data=[go.Candlestick(
            x=zoom_df.index,
            open=zoom_df['Open'], high=zoom_df['High'],
            low=zoom_df['Low'], close=zoom_df['Close'],
            name=signal_row['Ticker']
        )])

        # Entry, SL, TP Lines
        fig.add_hline(y=signal_row['Entry'], line_dash="dot", line_color="blue", annotation_text="Entry")
        fig.add_hline(y=signal_row['SL'], line_dash="dash", line_color="red", annotation_text="SL")
        fig.add_hline(y=signal_row['TP'], line_dash="dash", line_color="green", annotation_text="TP (2R)")
        
        fig.update_layout(title=f"{signal_row['Ticker']} {signal_row['Type']} Signal Details", xaxis_rangeslider_visible=False)
        st.plotly_chart(fig, use_container_width=True)

    else:
        st.warning("No engulfing patterns found for the selected criteria.")
else:
    st.info("Configure the parameters in the sidebar and click 'Run Market Scan'.")
