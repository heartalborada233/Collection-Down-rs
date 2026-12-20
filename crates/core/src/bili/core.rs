use crate::bili::{
    data::{
        ActDetailResponse, AssetBagResponse, CardItem, LotteryDetailResponse, LotteryListItem,
        MainApiDataRoot, RedeemItem, SearchItem, SearchResponse, SuitComponentResponse,
    },
    errors::BiliError,
};

#[derive(Clone)]
pub struct BiliSimpleClient {
    pub(crate) req_c: reqwest::Client,
}

#[derive(Debug, Clone, Default)]
pub struct LotteryItem {
    pub collect_list: Vec<RedeemItem>,
    pub card_list: Vec<CardItem>,
}

impl Default for BiliSimpleClient {
    fn default() -> Self {
        Self {
            req_c: crate::http_builder()
                .build()
                .expect("HTTP client initialization"),
        }
    }
}

impl BiliSimpleClient {
    pub fn new() -> Self {
        Self::default()
    }

    pub async fn search(&self, keyword: &str, page: u32) -> Result<Vec<SearchItem>, BiliError> {
        let url = url::Url::parse_with_params(
            "https://api.bilibili.com/x/garb/v2/mall/home/search",
            [("key_word", keyword), ("pn", &page.to_string())],
        )?;
        let resp: MainApiDataRoot<SearchResponse> = self.execute_json(self.req_c.get(url)).await?;
        resp.check_valid()?;
        Ok(resp
            .data
            .list
            .into_iter()
            .filter_map(SearchItem::supported)
            .collect())
    }

    /// 获取收藏集活动详情
    /// LotteryID 请通过 `get_act_all_lotteries` 获取
    pub async fn get_act_detail(&self, act_id: u64) -> Result<ActDetailResponse, BiliError> {
        let resp: MainApiDataRoot<ActDetailResponse> = self
            .get_json(
                format!(
                    "https://api.bilibili.com/x/vas/dlc_act/act/basic/v2?act_id={}",
                    act_id
                )
                .as_str(),
            )
            .await?;
        resp.check_valid()?;
        Ok(resp.data)
    }

    /// 获取活动下的所有卡池
    pub async fn get_act_all_lotteries(
        &self,
        act_id: u64,
    ) -> Result<Vec<LotteryListItem>, BiliError> {
        let resp: MainApiDataRoot<AssetBagResponse> = self
            .get_json(
                format!(
                    "https://api.bilibili.com/x/vas/dlc_act/asset_bag?act_id={}",
                    act_id
                )
                .as_str(),
            )
            .await?;
        resp.check_valid()?;
        Ok(resp.data.lottery_list)
    }

    /// 获取活动下的所有物品
    ///
    /// `lottery_id` 为 0 时获取所有物品, 否则获取指定卡池的物品
    pub async fn get_lottery_items(
        &self,
        act_id: u64,
        lottery_id: u64,
    ) -> Result<LotteryItem, BiliError> {
        let resp: MainApiDataRoot<AssetBagResponse> = self
            .get_json(
                format!(
                    "https://api.bilibili.com/x/vas/dlc_act/asset_bag?act_id={}&lottery_id={}",
                    act_id, lottery_id
                )
                .as_str(),
            )
            .await?;
        resp.check_valid()?;
        Ok(LotteryItem {
            collect_list: resp.data.collect_list,
            card_list: resp.data.card_list,
        })
    }

    /// 获取指定活动下的指定卡池详情
    ///
    /// DEPRECATED: 该接口已废弃, 请使用 `get_lottery_items` 获取卡池详情
    #[deprecated]
    pub async fn get_lottery_detail(
        &self,
        act_id: u64,
        lottery_id: u64,
    ) -> Result<LotteryDetailResponse, BiliError> {
        let resp: MainApiDataRoot<LotteryDetailResponse> = self
            .get_json(
                format!(
                    "https://api.bilibili.com/x/vas/dlc_act/lottery/home_detail/v2?act_id={}&lottery_id={}",
                    act_id, lottery_id
                )
                .as_str(),
            )
            .await?;
        resp.check_valid()?;
        Ok(resp.data)
    }

    /// 获取指定组件详情
    ///
    /// # Parameters
    /// - `component_id`: 组件 ID, 可通过 `get_lottery_items` 获取
    pub async fn get_component_detail(
        &self,
        component_id: u64,
    ) -> Result<SuitComponentResponse, BiliError> {
        let resp: MainApiDataRoot<SuitComponentResponse> = self
            .get_json(
                format!(
                    "https://api.bilibili.com/x/garb/v2/user/suit/benefit?item_id={}&part=emoji_package",
                    component_id
                )
                .as_str(),
            )
            .await?;
        resp.check_valid()?;
        Ok(resp.data)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn client() -> BiliSimpleClient {
        BiliSimpleClient::new()
    }

    #[tokio::test]
    async fn test_search() {
        let client = client();
        match client.search("BanGDream", 1).await {
            Ok(result) => println!("{result:#?}"),
            Err(err) => panic!("search failed: {err:#?}"),
        }
    }

    #[tokio::test]
    async fn test_get_act_detail() {
        let client = client();
        match client.get_act_detail(106726).await {
            Ok(result) => println!("{result:#?}"),
            Err(err) => panic!("get_act_detail failed: {err:#?}"),
        }
    }

    #[tokio::test]
    async fn test_get_act_all_lotteries() {
        let client = client();
        match client.get_act_all_lotteries(106726).await {
            Ok(result) => println!("{result:#?}"),
            Err(err) => panic!("get_act_all_lotteries failed: {err:#?}"),
        }
    }

    #[tokio::test]
    async fn test_get_lottery_items() {
        let client = client();
        match client.get_lottery_items(106726, 106727).await {
            Ok(result) => println!("{result:#?}"),
            Err(err) => panic!("get_lottery_items failed: {err:#?}"),
        }
    }

    #[tokio::test]
    #[allow(deprecated)]
    async fn test_get_lottery_detail() {
        let client = client();
        match client.get_lottery_detail(106726, 106727).await {
            Ok(result) => println!("{result:#?}"),
            Err(err) => panic!("get_lottery_detail failed: {err:#?}"),
        }
    }
}
