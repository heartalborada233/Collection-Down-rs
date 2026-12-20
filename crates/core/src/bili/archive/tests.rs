use super::*;
use std::{
    io::{BufRead, BufReader, Write},
    net::TcpListener,
    thread,
};

#[test]
fn csv_accepts_bom_quotes_newlines_and_reordered_columns() {
    let csv = "\u{feff}status,act_title,act_id,extra\r\n\
               true,\"BanG Dream!Hello,Happy World!\",106000,y\r\n\
               TRUE,\"中文\"\"测试\"\"\r\n第二行\",106,x\r\n\
               TrUe,黎歌Neeko,106726,\r\n\
               false,下架,107,z\r\n\
               true,重复,106,z\r\n\
               TRUE,无效,0,z\r\n\
               true,错误,abc,z\r\n\
               true,,120,z\r\n\
               TRUE,缺少 ID\r\n";
    let archive = Archive::parse(csv.as_bytes()).unwrap();
    assert_eq!(archive.rows.len(), 3);
    assert_eq!(archive.rows[0].name, "BanG Dream!Hello,Happy World!");
    assert_eq!(archive.rows[1].name, "中文\"测试\" 第二行");
    assert_eq!(archive.find("  banGdream "), [0]);
    assert_eq!(archive.find("中文"), [1]);
    assert_eq!(archive.find("黎歌neeko"), [2]);
    assert_eq!(archive.find("#106"), [1, 0, 2]);
    assert_eq!(archive.find("106726"), [2]);
    assert!(archive.find("下架").is_empty());
    assert_eq!(archive.find(""), [0, 1, 2]);
}

#[test]
fn invalid_responses_do_not_replace_an_index() {
    for data in [
        b"<html>proxy error</html>".as_slice(),
        b"act_id,act_title\n1,name\n",
        b"act_id,act_title,status\n1,name,false\n",
        b"act_id,act_title,status\n1,\xff,true\n",
    ] {
        assert!(Archive::parse(data).is_err());
    }
    assert!(Archive::parse(&vec![b' '; MAX_BYTES + 1]).is_err());
}

fn server(
    responses: Vec<(&'static str, &'static str)>,
) -> (String, thread::JoinHandle<Vec<String>>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/index.csv", listener.local_addr().unwrap());
    let task = thread::spawn(move || {
        responses.into_iter().map(|(status, body)| {
            let (mut stream, _) = listener.accept().unwrap();
            let request = BufReader::new(&stream).lines().map(Result::unwrap)
                .take_while(|line| !line.is_empty()).collect::<Vec<_>>().join("\n");
            write!(stream, "HTTP/1.1 {status}\r\nConnection: close\r\nETag: \"test\"\r\nContent-Length: {}\r\n\r\n{body}", body.len()).unwrap();
            request.to_ascii_lowercase()
        }).collect()
    });
    (url, task)
}

#[tokio::test]
async fn bad_proxy_is_skipped_and_etag_is_scoped_to_the_winning_url() {
    let client = BiliSimpleClient::new();
    let (invalid, a) = server(vec![("200 OK", "<html>not CSV</html>")]);
    let (good, b) = server(vec![
        ("200 OK", "act_id,act_title,status\n106726,黎歌Neeko,TRUE\n"),
        ("304 Not Modified", ""),
        ("503 Unavailable", ""),
    ]);
    let (backup, c) = server(vec![("200 OK", "act_id,act_title,status\n10,备用,true\n")]);
    let first = Archive::first_valid(&client, vec![invalid, good.clone()], None)
        .await
        .unwrap();
    assert_eq!(first.rows[0].id, 106726);
    let routes = vec![backup, good];
    let second = Archive::first_valid(&client, routes.clone(), Some(first.clone()))
        .await
        .unwrap();
    assert!(Arc::ptr_eq(&first, &second));
    let refreshed = Archive::first_valid(&client, routes, Some(second))
        .await
        .unwrap();
    assert_eq!(refreshed.rows[0].name, "备用");
    assert_eq!(a.join().unwrap().len(), 1);
    let requests = b.join().unwrap();
    assert!(!requests[0].contains("if-none-match"));
    assert!(requests[1].contains("if-none-match: \"test\""));
    assert!(!c.join().unwrap()[0].contains("if-none-match"));
}

#[tokio::test]
async fn a_stalled_proxy_does_not_block_a_healthy_backup() {
    // 只监听不应答，在第一条线路的超时之前就应拿到第二条的有效数据。
    let slow = TcpListener::bind("127.0.0.1:0").unwrap();
    let stalled = format!("http://{}/index.csv", slow.local_addr().unwrap());
    let (backup, handle) = server(vec![("200 OK", "act_id,act_title,status\n42,test,true\n")]);
    let client = BiliSimpleClient::new();
    let result = timeout(
        Duration::from_secs(4),
        Archive::first_valid(&client, vec![stalled, backup], None),
    )
    .await
    .expect("备用线路没有及时启用")
    .unwrap();
    assert_eq!(result.rows[0].id, 42);
    handle.join().unwrap();
}

#[tokio::test]
async fn not_modified_without_a_cache_cannot_be_used() {
    let (url, handle) = server(vec![("304 Not Modified", "")]);
    assert!(
        Archive::first_valid(&BiliSimpleClient::new(), vec![url], None)
            .await
            .is_err()
    );
    handle.join().unwrap();
}
